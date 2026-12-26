Scriptname SLOVE_Expressions extends ActiveMagicEffect
{Per-actor facial expressions for SLO VE scenes. Ported from
 HentairimExpressions; driven by SLOVE_Director labels and JSON face presets.}

SLOVE_Director Property MasterScript Auto
SexLabFramework Property SexLab Auto
SexLabThread CurrentThread = None
actor Actorref
int position
string role = "c"
int Phase = 1
string LabelGroup

Event OnEffectStart(Actor akTarget, Actor akCaster)
	Actorref = akTarget
	PrintDebug("Effect Start for " + Actorref.getdisplayname() )
	;start from a known-clean marker so a fresh instance (LipSyncBlockedForFace
	;defaults false) never inherits a stale 1 left by an abnormal prior teardown
	StorageUtil.SetIntValue(Actorref, "SLOVE_FaceOwnsMouth_Expr", 0)
	PerformInitialization()

EndEvent

Event OnEffectFinish(Actor akTarget, Actor akCaster)
	;last-resort cleanup: fires whenever the spell is removed, even if the
	;OnUpdate chain died and RemoveExpressions never ran for this instance
	ApplyFaceMouthOwnership(false) ;release any lipsync block we placed
	resetexpressions()
	RemoveTongue()
	CleanupTongueItem()
EndEvent

Function PerformInitialization()
	PrintDebug("Perform Initialization")

	CurrentThread = Sexlab.GetThreadByActor(Actorref)
	if CurrentThread == none
		;the spell landed as the scene was already dying (or on the wrong actor) -
		;bail cleanly instead of limping on with a half-initialized instance
		PrintDebug("no SexLab thread for this actor - removing expressions spell")
		SceneEnded = true
		RemoveExpressions()
		return
	endif
	;establish positions
	position = CurrentThread.GetPositionIdx(actorref)

	RegisterForTheEventsWeNeed()

	;Base Hentairim Preparation
	InitializeConfigandForms()
	;roll this scene's expression group (a/b/c) and look direction. Without this
	;call the group letter stays "a" forever and the b/c preset groups shipped in
	;the expression JSONs are unreachable (the function existed but was never
	;called - dead in Hentairim too)
	ResetHentaiExpressionGroup()
	;before HentairimPrepare: its first label read can call AddTongue, which needs
	;HasMFEE / HasMFEEVanillaRace (the MFEE tongue path, ForeignMFEETongue)
	CheckHasMFEE()
	HentairimPrepare()
	printdebug("initialized complete")
	RegisterForSingleUpdate(0.1)
EndFunction

Function RegisterForTheEventsWeNeed()
	printdebug("Registering Event")
	RegisterForModEvent("AnimationEnd", "ExpressionsSceneEnd")
	RegisterForModEvent("SexLabOrgasmSeparate", "ExpressionsOrgasm")
	RegisterForModEvent("StageStart", "ExpressionsOnStageStart")
	;SexLab Survival drives the player's face during its ahegao - yield to it while it's on
	RegisterForModEvent("_SLS_AhegaoStateChange", "OnSLSAhegaoStateChange")

EndFunction

;-----------------------SLS ahegao yield-----------------------
bool SLSAhegaoActive = false
;true while the orgasm / huge-partner ahegao face owns the open mouth and we've
;told AudioUtil to block this actor's lipsync so a playing line can't flap the
;jaw over the climax face (see ApplyFaceMouthOwnership)
bool LipSyncBlockedForFace = false

;-----------------------External ahegao yield-----------------------
;signals that ANOTHER mod is driving this actor's ahegao face, so we pause our
;own expression writes (like the SLS yield above) while it is active. Two
;signals, both configurable and empty-safe (zero cost when unset):
;  - expressions.ahegaoitems: worn item forms (Plugin.esp|FormID)
;  - expressions.ahegaostoragekeys: StorageUtil int keys > 0 on the actor (e.g.
;    the Artsick Ahegao mod's "TongueOn"), which catches a mod's whole tongue
;    set in one check instead of listing every armor variant.
Form[] AhegaoItems
int AhegaoItemCount = 0
string[] AhegaoStorageKeys
int AhegaoStorageKeyCount = 0
bool ExternalAhegaoYieldActive = false
;a face mute (SLOVE_Mute_* with numArg >= 1) has been seen on this actor and was
;not lifted while the scene ran. A latch, so the teardown's verdict on the face
;does not hang on re-judging the mute at that late moment (the next scene on
;the thread may already have moved the floor) - see OnUpdate, resetexpressions
bool FaceHandedOver = false
;SexLab P+ 2.19+ interaction API is there (SLOVE_Utils.HasInteractionAPI), probed
;once in InitializeConfigandForms - see InteractionsLive
bool HasInteractions = false

Event OnSLSAhegaoStateChange(string eventName, string argString, float argNum, form sender)
	;SLS ahegao is a player-only face; ignore for NPC instances
	if !IsPlayer
		return
	endif
	if argNum >= 0.5
		SLSAhegaoActive = true
		printdebug("SLS ahegao started - pausing Hentairim expressions")
		;drop our own tongue so it doesn't clash with the ahegao face SLS applies
		RemoveTongue()
		;the Director owns the mouth marker during the SLS ahegao. Clear our own
		;contribution so PlaySound sees only the Director's; the next full pass on
		;resume re-asserts it if a climax face is still up.
		LipSyncBlockedForFace = false
		StorageUtil.SetIntValue(actorref, "SLOVE_FaceOwnsMouth_Expr", 0)
	else
		SLSAhegaoActive = false
		printdebug("SLS ahegao ended - resuming Hentairim expressions")
		CachedLabelGroup = "" ;force a fresh full pass on resume
	endif
EndEvent

Function ApplyFaceMouthOwnership(bool faceOwnsMouth)
	;while a face holds the mouth (the orgasm face, a tongue, an MFEE ahegao: the
	;caller decides), mark this actor so PlaySound plays voice lines with
	;blockLipSync=true - a line can't then move the jaw under that face. Cleared
	;when it ends. No-op while the state hasn't changed. The Director ORs this
	;with its own SLS flag.
	if faceOwnsMouth == LipSyncBlockedForFace
		return
	endif
	LipSyncBlockedForFace = faceOwnsMouth
	StorageUtil.SetIntValue(actorref, "SLOVE_FaceOwnsMouth_Expr", faceOwnsMouth as int)
	if faceOwnsMouth && AudioUtil.IsLipSyncActive(actorref)
		;blockLipSync gates only lines started from now on - also stop the
		;in-flight envelope so the currently playing line can't keep flapping
		;the jaw over the face that just claimed the mouth
		AudioUtil.StopLipSync(actorref)
	endif
	printdebug("Climax/ahegao face mouth ownership - lipsync blocked = " + faceOwnsMouth)
EndFunction

bool SceneEnded = false
Event ExpressionsSceneEnd(string eventName, string argString, float argNum, form sender)
	;event-driven cleanup: don't depend on the OnUpdate chain surviving to its
	;next tick - a dropped update used to leave face and tongue stuck forever
	if argString as Int == ThreadID
		SceneEnded = true
		RemoveExpressions()
	endif
EndEvent


Event ExpressionsOnStageStart(string eventName, string argString, float argNum, form sender)
	if argString as Int == ThreadID
		position = currentthread.getpositionidx(actorref)
		;re-assert SexLab's ForceOpenMouth for a tongue-wearer. The equip-time OpenMouth
		;in AddTongue can miss the penetrated partner (SexLab FindSlot not resolved yet),
		;leaving ForceOpenMouth false - SexLab then CLOSES that mouth every ~1s (its
		;RefreshExpressionEx). Stage start runs with the aliases fully resolved, so
		;re-setting it here makes it stick. Once per stage, not per pass (per-pass
		;regressed the primary). P+ only API. Released in RemoveTongue/CleanupTongueItem.
		if EquippedTongue() || MFEEAddTongue
			SetSexLabForceOpenMouth(actorref, true)
		endif
	endif
EndEvent

float LastOrgasmtime

Event ExpressionsOrgasm(Form akactor, Int thread)
	If akactor != actorRef
		Return
	EndIf
	IsOrgasming = true
	LastOrgasmtime =  CurrentThread.GetTimeTotal()

EndEvent

;-----------------------Breathing micro-pass + preset cache state-----------------------
int TicksUntilFull = 0
int UpdateDeferCount = 0 ;bounded retries while the director is mid-update; force-proceed past the cap so a stuck flag can't freeze the face
int BreathBase0 = 0
bool BreathingAllowed = false
bool HoldMouthOpenTick = false ;tongue out + we own the mouth: BreathePass re-opens it each sub-tick
int enablebreathing = 1
float breathingupdateinseconds = 0.55
float tonguemouthopenthreshold = 0.4
float tongueretractgraceseconds = 2.0
float smoothspeed = 0.75 ;Mfg Fix NG transition speed of the face writes (lower = faster, 0 = at once)
bool YieldMouthToPPA = false ;expressions.ppadrivesmouth, and PPA's own expression system on (see PPAOwnsMouth)
float PPAMouthSeenAt = 0.0 ;real time PPA last reported a partner at this actor's mouth
bool PPAMouthLogged = false ;the yield state printdebug last reported, so it logs the edges only
;how long the yield outlasts PPA's last mouth reading: bridges the frames where the tip
;leaves the lips between strokes, so a pass landing on one keeps off the jaw
Float Property PPAMouthHoldSeconds = 3.0 AutoReadOnly

;per-pass PPA snapshot (see FullExpressionPass) - the penetration checks read
;these instead of calling the bridge natives on every check
int PassPPACtx = 0
float PassPPADepth = 0.0
int PassPPASites = 0 ;every partner's site, 1 << site (value 2, bit 1 = a partner at the mouth)
;intense flag cached at full-pass time so the 0.55s breathing tick doesn't
;re-derive it with StringUtil calls
bool BreathIntense = false

string CachedLabelGroup = ""
float[] CachedPhase1
float[] CachedPhase2
float[] CachedPhase3
float[] CachedPhase4
float[] CachedPhase5
int[] CachedVariance
bool CacheLoadedIntense = false
bool CacheUsedFallback = false
float[] BlowjobOverrideF
float[] BrokenOverrideF
float[] TongueOutOverrideF
;compact form of the tongue-out preset's NON-ZERO phoneme channels (ids + 0-100 values),
;built by BuildTongueHold: the mouth held open while a tongue is out. Every hold path
;reads this one list, so the full pass and the sub-tick can't drift apart.
int[] TongueHoldIds
int[] TongueHoldVals
int TongueHoldCount = 0
float[] KisOverrideF
float[] CunOverrideF

Event OnUpdate()

	if SceneEnded
		RemoveExpressions()
		return
	endif

	;poll for an external ahegao (another mod owning this actor's face) - a worn
	;item or a StorageUtil key. The SLS yield is event-driven and player-only;
	;this covers any mod that signals ahegao by an item or a per-actor key, on
	;any actor. Transition once so we drop the tongue / hand back the mouth on
	;enter and force a fresh pass on exit.
	;An external mute that also took the face (SLOVE_Mute_Stage / SLOVE_Mute_Scene with
	;numArg >= 1, see SLOVE_Utils) rides the same yield: the muting mod paints this
	;face now, so ours would only flicker against it. Nothing about a mute changes
	;when the scene ends, so the yield holds through this effect's teardown as well.
	bool facemuted = SLOVE_Utils.MuteLevel(actorref, ThreadID) >= 2
	bool extAhegao = facemuted || ExternalAhegaoActive()
	if facemuted
		FaceHandedOver = true
	elseif FaceHandedOver
		;the face mute is no longer in force. Lifted while the scene runs: the face
		;is ours again. With the scene gone, the mute went with it - stay out of the
		;face and let the yield branch below tear this effect down
		if SceneGone()
			extAhegao = true
		else
			FaceHandedOver = false
		endif
	endif
	if extAhegao && !ExternalAhegaoYieldActive
		ExternalAhegaoYieldActive = true
		printdebug("External face owner (ahegao item / storage key / mute event) - pausing expressions")
		RemoveTongue()
		LipSyncBlockedForFace = false
		StorageUtil.SetIntValue(actorref, "SLOVE_FaceOwnsMouth_Expr", 0)
	elseif !extAhegao && ExternalAhegaoYieldActive
		ExternalAhegaoYieldActive = false
		CachedLabelGroup = ""
		printdebug("External face owner released - resuming expressions")
	endif

	if SLSAhegaoActive || extAhegao
		;an external ahegao owns the face right now - don't fight it. Keep the loop
		;ticking so we pick straight back up once it ends.
		;Our painted MFEE ahegao is a morph that face never overwrites, and it carries a
		;tongue: beside that mod's tongue it is a second one. Every tick, not only on
		;entry: a pass that was running as the yield began can repaint it. Free unless
		;ours is up
		RetractOwnAhegao()
		;...but not for ever: this branch returns before FullExpressionPass, whose
		;scene-gone test is the backstop for an AnimationEnd that never reached us.
		;A face mute holds this branch for whole scenes, so make the test here too.
		if SceneGone()
			SceneEnded = true
			RemoveExpressions()
			return
		endif
		float idleinterval = breathingupdateinseconds
		if idleinterval <= 0.0
			idleinterval = 0.5
		endif
		RegisterForSingleUpdate(idleinterval)
		return
	endif

	bool breathingon = enablebreathing == 1 && breathingupdateinseconds > 0.0

	if !breathingon || TicksUntilFull <= 0
		if !FullExpressionPass()
			;director mid-update: retry shortly via the chain instead of pinning
			;this thread in a wait loop (N actor instances would all block at once)
			RegisterForSingleUpdate(0.2)
			return
		endif

		if SceneEnded
			;the scene ended while this cycle was mid-application - the event
			;handler's reset already ran, so re-clean the frame we just applied
			RemoveExpressions()
			return
		endif

		float fullinterval = GetExpressionUpdateSeconds()
		int fullticks = 0
		if breathingon
			fullticks = ((fullinterval / breathingupdateinseconds) + 0.5) as int
		endif
		if fullticks <= 1
			TicksUntilFull = 0
			RegisterForSingleUpdate(fullinterval)
		else
			TicksUntilFull = fullticks - 1
			RegisterForSingleUpdate(breathingupdateinseconds)
		endif
	else
		TicksUntilFull -= 1
		BreathePass()

		if SceneEnded
			RemoveExpressions()
			return
		endif
		RegisterForSingleUpdate(breathingupdateinseconds)
	endif

EndEvent

;returns false when the director is mid-update and the pass should be retried
;shortly by the caller; true when the pass ran (or the scene ended)
Bool Function FullExpressionPass()

	;Ends if actor is no longer in scene but magic stuck for some reason. AnimationisEnding
	;is the PC scene's teardown flag - honor it only for a PC-scene actor, else a concurrent
	;PC scene ending would wrongly end this NPC-scene effect. NPC scenes end on their own
	;thread going away.
	if SceneGone()
		SceneEnded = true
		RemoveExpressions()
		return true
	endif

	if MasterScript.isupdating()
		UpdateDeferCount = UpdateDeferCount + 1
		if UpdateDeferCount < 25 ;~5s of 0.2s retries before giving up
			printdebug("Director updating - deferring this expression pass")
			return false
		endif
		printdebug("Director still updating after failsafe - proceeding anyway")
	endif
	UpdateDeferCount = 0

	;one PPA snapshot per pass: the penetration checks below may run several
	;times this cycle, and each native getter takes the bridge's lock
	PassPPACtx = 0
	PassPPADepth = 0.0
	PassPPASites = 0
	if SLOVE_PPA.IsConnected()
		float[] ppaSnap = SLOVE_PPA.GetSnapshot(actorref)
		PassPPACtx = SLOVE_PPA.CtxOf(ppaSnap)
		if PassPPACtx > 0
			PassPPADepth = SLOVE_PPA.DepthOf(ppaSnap)
		endif
		if ppaSnap.length > 3
			PassPPASites = ppaSnap[3] as int
		endif
	endif

	HentairimUpdateStageData()

	;if still orgasming, maintain orgasm face
	if GetSecondsSinceLastOrgasm() > 4
		IsOrgasming = false
	endif

	;set Role
	if IsVictim && !isbroken()
		Role = "v"
	else
		Role = "c"
	endif

	;Check if should add tongue or ahegao
	if !IsBroken() && HasMFEE && EnabledMFEEAhegao == 1
		if MFEEAddAhegao
			MFEEAddAhegao = false
			;retract the painted ahegao - clearing the flag alone leaves the MFEE
			;morph at 100 until scene-end RevertExpression
			MuFacialExpressionExtended.SetExpressionByNumber(actorref, 0, 0, 0)
		endif
	endif

	;a gag locked on mid-scene owns the mouth - retract any tongue already out.
	;AddTongue is gag-gated so a fresh tongue never appears while gagged, but a gag
	;equipped AFTER the tongue showed needs this. Doubly so now the tongue shares the
	;DD gag biped slot (44): a worn tongue and the gag would otherwise fight for the
	;slot, and the MFEE morph tongue (no slot) is only cleared by this explicit retract.
	bool gagged = HasDeviousGag(actorref)
	if gagged && (FHUTongueShown || MFEEAddTongue || EquippedTongue())
		printdebug("Gag equipped mid-scene - retracting tongue")
		RemoveTongue()
	endif

	if MouthOccupiedByPenis() && removetongueonblowjob == 1
		RemoveTongue()
		printdebug("Removing Tongue during  blowjob")
	elseif IsBroken() && HasMFEE && EnabledMFEEAhegao == 1
		RemoveTongue()
		MFEEAddAhegao = true
		printdebug("Starting MFEE Ahegao")
	endif

	;jaw gate: retry a suppressed tongue, or drop an active one whose mouth stayed closed
	UpdateTongueJawGate()

	;double-tongue guard. AddTongue shows the MFEE morph OR the armor, never both, so
	;what is left to catch is another mod's MFEE tongue-out or ahegao painted while
	;ours is out: it takes over and ours goes, the same rule AddTongue applies before
	;showing one (ForeignMFEETongue; unpainting another mod's morph would just fight
	;its repaint). Another mod's ARMOR tongue is not seen here: EquippedTongue knows
	;only SLO VE's ten (Fill Her Up's sit on slot 55); those reach us through
	;expressions.ahegaoitems
	bool tonguearmorworn = EquippedTongue()
	if (MFEEAddTongue && tonguearmorworn) || ((MFEEAddTongue || tonguearmorworn) && ForeignMFEETongue())
		if MFEEAddTongue && tonguearmorworn
			printdebug("Double tongue: our MFEE tongue and an armor tongue of ours are both out - retracting the MFEE one")
		else
			printdebug("Double tongue: another mod's MFEE tongue or ahegao is painted - retracting ours")
		endif
		RemoveTongue()
		tonguearmorworn = EquippedTongue()
	endif

	;PPA opens this mouth itself while it measures a penis there: keep our phonemes off it
	bool ppaMouth = PPAOwnsMouth()

	if IsUnconcious()
		MfgConsoleFunc.SetModifier(actorref, 0, 100) ;left blink
		MfgConsoleFunc.SetModifier(actorref, 1, 100) ;right blink
		if !AudioUtil.IsLipSyncActive(actorref) && !ppaMouth ;the DLL (or PPA) owns the jaw
			MfgConsoleFunc.SetPhoneme(actorref,0,60) ; aah
		endif
		BreathingAllowed = false
		AdvancePhase()
		return true
	endif

	if !BlowjobOverrideF
		;stale save with an older script version mid-scene - reload config and presets
		InitializeConfigandForms()
	endif

	LabelGroup = Role + GetHentaiExpression() + ExpressionGroup
	string PhaseLookup = LabelGroup + Phase
	printdebug("Expression Looking up : " + PhaseLookup)

	EnsurePhaseCache()

	int varPct = CachedVariance[Phase - 1]
	if varPct < 0
		printdebug(" Expressions : " + PhaseLookup + " missing in " + ExpressionsFile + " even after fallback. Skipping expression this cycle.")
		BreathingAllowed = false
		AdvancePhase()
		return true
	endif

	bool mouthblowjob = IsSuckingoffOther() || gagged
	;enableahegao gates only the hugePP arm; a broken actor always gets the broken
	;face. The hugePP ahegao is measurement-gated: the labels decide penetration,
	;and MeasuredPenetrationActive() suppresses it when the PPA bridge reports the
	;partner isn't actually inserted (returns true when no bridge, so labels alone
	;drive it then)
	bool brokenface = (enableahegao == 1 && ishugepp && IsgettingPenetrated() && MeasuredPenetrationActive()) || (IsBroken() && (PenisActionlabel != "LDI" || Penetrationlabel != "LDI" || StimulationLabel != "LDI" || OralLabel != "LDI"))

	;who holds the mouth this pass, so that voice lines play without lipsync (else a
	;playing line lipsyncs over the held mouth). Released once none of them is active.
	;The broken / huge-partner face is NOT one of them on its own: its preset
	;(brokenmodifieroverride) is eyes and brows, no phonemes, so the mouth is the
	;ordinary phase mouth and a line may move it. Blocking on brokenface alone left a
	;broken actor talking with a still mouth for the whole break, hours of game time.
	;It holds the mouth only where MFEE's ahegao goes on top (painted below under this
	;same test): that expression carries its own tongue, which a moving jaw clips
	bool ahegaomouth = enableahegao == 1 && brokenface && HasMFEEVanillaRace && !tonguearmorworn
	ApplyFaceMouthOwnership(IsOrgasming || ahegaomouth || MFEEAddAhegao || MFEEAddTongue || tonguearmorworn)

	float[] result = BuildTickPreset(GetCachedPhase(Phase), varPct, mouthblowjob, brokenface)

	;MFEE side effects, hoisted out of the per-cell loops so they run once per cycle
	if MFEEAddAhegao
		if MuFacialExpressionExtended.GetExpressionValueByNumber(actorref,0,0) != 100
			MuFacialExpressionExtended.SetExpressionByNumber(actorref,0,0,100) ;ahegao 1
		endif
		;the ahegao has its own tongue out and down. Ours was retracted by the RemoveTongue
		;that set MFEEAddAhegao, and AddTongue stays off while it is set, so a tongue morph
		;painted now is another mod's: left to it (zeroing it every pass fought its repaint)
		if MfgConsoleFunc.GetModifier(actorref, 11) != 50
			MfgConsoleFunc.SetModifier(actorref, 11, ahegaolookupmodifier) ;look up 50
		endif
	else
		if !mouthblowjob && MFEEAddTongue
			;apply MFEE tongue out and down
			if MuFacialExpressionExtended.GetExpressionValueByNumber(actorref,8,0) != 100 || MuFacialExpressionExtended.GetExpressionValueByNumber(actorref,8,2) != 100
				MuFacialExpressionExtended.SetExpressionByNumber(actorref,8,0,100) ;tongueout
				MuFacialExpressionExtended.SetExpressionByNumber(actorref,8,2,100) ;tongue down
			endif
		endif
		;enableahegao is the master switch for the MFEE mood-ahegao overlay: with it
		;off, a broken actor still gets the broken-face PRESET (built above), just not
		;the MFEE expression-0 ahegao painted on top here
		;the ARMOR tongue is the primary tongue: while it is equipped we do NOT paint
		;the MFEE ahegao (expression 0 carries its own tongue, which would double up).
		;PaintedVanillaAhegao marks the ahegao as ours. One another mod painted (either
		;mood ahegao) is neither painted over nor retracted here (the old retract zeroed
		;it every pass, fighting that mod); it keeps our tongue off instead
		;(ForeignMFEETongue). Ours found below 100 (a load: MFEE saves no morph; facefix)
		;is painted again while the face calls for it
		if ahegaomouth
			int ahegaoval = MuFacialExpressionExtended.GetExpressionValueByNumber(actorref,0,0)
			if ahegaoval != 100 && (PaintedVanillaAhegao || (ahegaoval == 0 && MuFacialExpressionExtended.GetExpressionValueByNumber(actorref,0,1) == 0))
				MuFacialExpressionExtended.SetExpressionByNumber(actorref,0,0,100) ;ahegao 1
				PaintedVanillaAhegao = true
			endif
		elseif PaintedVanillaAhegao
			;the broken face ended mid-scene, or the armor tongue took over - retract the
			;painted ahegao (it otherwise persists until scene-end RevertExpression)
			PaintedVanillaAhegao = false
			MuFacialExpressionExtended.SetExpressionByNumber(actorref,0,0,0)
		endif
	endif

	;baseline for the cheap breathing ticks between full passes - taken from the
	;preset BEFORE any lipsync yield below overwrites the mouth channels
	BreathBase0 = (result[0] * 100.0) as int

	;lipsync yield (AudioUtil contract): while the DLL drives this actor's mouth
	;from the playing clip's envelope, don't fight it over the jaw - retarget the
	;two channels it owns (0 Aah / 1 BigAah) to their CURRENT values so the smooth
	;apply is a no-op on them while the rest of the face still updates. Skipped when
	;the climax face owns the mouth (lipsync is blocked): apply the face's mouth in full.
	;Not needed while PPA has the mouth: the apply below then skips every phoneme.
	if AudioUtil.IsLipSyncActive(actorref) && !LipSyncBlockedForFace && !ppaMouth
		int curAah = MfgConsoleFunc.GetPhoneme(actorref, 0)
		int curBigAah = MfgConsoleFunc.GetPhoneme(actorref, 1)
		if curAah >= 0
			result[0] = curAah / 100.0
		endif
		if curBigAah >= 0
			result[1] = curBigAah / 100.0
		endif
	endif

	;A visible tongue needs the mouth held open. We used to get that for free from the
	;licker's moan lipsync, but an oral giver's lines are now lipsync-blocked (the Director's
	;FaceOwnsMouth/IsOralGiver fix), and some tongue branches leave the jaw shut - the MFEE
	;tongue path when tonguephonemebigaah is unconfigured (0), or a cun/blowjob mislabel that
	;falls through the tongue-out branch - so the tongue would poke through a closed mouth.
	;Force the tongue hold (the tongueoutphonemeoverride preset's non-zero channels, see
	;BuildTongueHold - the jaw openers GetMeasuredMouthOpen keys on, so this also keeps the
	;jaw gate from retracting the tongue) whenever a tongue is out and lipsync isn't actively
	;driving the mouth. The preset's zero channels (e.g. MFEE's 'oh') are left untouched.
	;cache the hold condition. The same hold is re-applied each sub-tick in BreathePass via
	;OpenMouth - so the full pass and the sub-tick use the SAME shape (no pulsing).
	HoldMouthOpenTick = (EquippedTongue() || MFEEAddTongue) && !(AudioUtil.IsLipSyncActive(actorref) && !LipSyncBlockedForFace)

	;TEMP DIAGNOSTIC (tongue clip) - commented out for release. Re-enable to trace, per
	;pass for a tongue-wearer, the mouth read at pass start vs the values being applied.
	;if EquippedTongue() || MFEEAddTongue
	;	int dbgAhegaoVal = -1
	;	if HasMFEE || HasMFEEVanillaRace
	;		dbgAhegaoVal = MuFacialExpressionExtended.GetExpressionValueByNumber(actorref, 0, 0)
	;	endif
	;	printdebug("TONGUE-MOUTH eq=" + EquippedTongue() + " shown=" + FHUTongueShown + " isPlayer=" + IsPlayer + " cun=" + IsCunnilingus() + " blocked=" + LipSyncBlockedForFace + " lsActive=" + AudioUtil.IsLipSyncActive(actorref) + " | preMouth aah=" + MfgConsoleFunc.GetPhoneme(actorref, 0) + " bigaah=" + MfgConsoleFunc.GetPhoneme(actorref, 1) + " -> apply r0=" + result[0] + " r1=" + result[1] + " | MFEE hasMFEE=" + HasMFEE + " vanilla=" + HasMFEEVanillaRace + " ahegaoVal=" + dbgAhegaoVal + " mfeeTongue=" + MFEEAddTongue + " broken=" + brokenface)
	;endif

	;wire the tongue hold straight into result (fractions of its 0-100 values) so the single
	;smooth apply below carries it - the same mouth OpenMouth applies in BreathePass, without
	;extra SetPhoneme calls. Both read TongueHoldIds/Vals, so the two can't drift apart.
	if HoldMouthOpenTick
		if TongueHoldCount == 0 ;instance resumed from a save made before the hold list existed
			BuildTongueHold()
		endif
		int holdIdx = 0
		while holdIdx < TongueHoldCount
			result[TongueHoldIds[holdIdx]] = TongueHoldVals[holdIdx] / 100.0
			holdIdx += 1
		endwhile
	endif

	;PPA has the mouth: apply the face without its 16 phonemes (Mfg Fix NG's open-mouth
	;flag skips them), so PPA's own mouth preset drives the jaw from its measurement while
	;eyes, brows and mood stay ours. A tongue hold keeps the phonemes: the tongue needs
	;the jaw held open whatever PPA does with it.
	bool skipPhonemes = ppaMouth && !HoldMouthOpenTick
	if skipPhonemes != PPAMouthLogged
		PPAMouthLogged = skipPhonemes
		if skipPhonemes
			printdebug("PPA measures a partner at the mouth - jaw left to PPA's mouth preset")
		else
			printdebug("PPA mouth yield over - SLO VE drives the jaw again")
		endif
	endif
	;smoothspeed is Mfg Fix NG's per-actor transition speed (lower = faster, 0 = at
	;once). It STAYS on the actor after this write and slides every channel toward
	;its target at 1/speed units per second - AudioUtil's per-frame lipsync writes
	;included. 0.75 blends the face nicely but smears an authored .lip file's
	;articulation into a loudness-looking jaw; packs that ship lip files lower it.
	MfgConsoleFuncExt.ApplyExpressionPresetSmooth(actorref, result, skipPhonemes, 0, 1.0, 1.0, 1.0, smoothspeed)
	BreathIntense = Isintense()
	BreathingAllowed = !(ppaMouth || mouthblowjob || MFEEAddTongue || MFEEAddAhegao || EquippedTongue() || IsKissing() || IsCunnilingus())

	AdvancePhase()

	return true
EndFunction

Function AdvancePhase()
	if phase >= 5
		phase = 1
	else
		phase += 1
	endif
EndFunction

Function BreathePass()
	;cheap sub-tick: no MasterScript/SexLab/Json calls, just a mouth nudge around the last applied face
	;while a tongue is out, re-apply the FULL open mouth every sub-tick (~0.55s) instead of
	;breathing: a repeating NiNode rebuild (e.g. FHU inflation on the penetrated actor) keeps
	;zeroing the jaw, and the full pass (~2s) is too slow to hold it - this fast re-apply is.
	if HoldMouthOpenTick
		OpenMouth(actorref)
		return
	endif
	if !BreathingAllowed
		return
	endif

	;a voice line is moving this mouth right now - breathing would stomp the
	;DLL's per-frame Aah writes at 0.55s cadence. It resumes next tick after
	;the clip ends (lipsync zeroes the mouth, the nudge reopens it naturally)
	if AudioUtil.IsLipSyncActive(actorref)
		return
	endif

	int amp = 8
	if BreathIntense ;cached at full-pass time - no StringUtil calls per tick
		amp = 15
	endif

	int v = BreathBase0 + Utility.RandomInt(0 - amp, amp)
	if v < 0
		v = 0
	elseif v > 100
		v = 100
	endif

	;the nudge's own slide, unless the configured face speed is faster: the speed
	;sticks to the actor, and a line starting before the next full pass would
	;otherwise lipsync through this slower one
	float nudgespeed = 0.4
	if smoothspeed < nudgespeed
		nudgespeed = smoothspeed
	endif
	MfgConsoleFuncExt.SetPhoneme(actorref, 0, v, nudgespeed)
EndFunction

Float[] Function BuildTickPreset(float[] base, int varPct, bool mouthblowjob, bool brokenface)
	;build a fresh preset from the cached base - the cached arrays are shared and must never be written to
	float[] result = new float[32]

	bool mouthtongueout = EquippedTongue()
	bool mouthkis = IsKissing()
	bool mouthcun = IsCunnilingus() || OralLabel == "RIM" ;a rimming mouth uses the licking preset when no tongue is out
	bool cowgirl = IsCowgirl()
	bool doggy = false
	if !MFEEAddAhegao && !brokenface && !cowgirl
		doggy = SceneTagDoggy && IsgettingPenetrated()
	endif

	;phonemes 0-15
	int i = 0
	while i <= 15
		if MFEEAddAhegao
			if i == 1
				result[i] = ahegaophonemebigaah / 100.0 ;phoneme 1 big aah
			else
				result[i] = 0.0
			endif
		elseif mouthblowjob
			result[i] = BlowjobOverrideF[i]
		elseif MFEEAddTongue
			if i == 1
				result[i] = tonguephonemebigaah / 100.0
			elseif i == 11
				result[i] = tonguephonemeoh / 100.0
			else
				result[i] = 0.0
			endif
		elseif mouthtongueout
			result[i] = TongueOutOverrideF[i]
		elseif mouthkis
			result[i] = KisOverrideF[i]
		elseif mouthcun
			result[i] = CunOverrideF[i]
		else
			float lo = base[i] * (100 - varPct) / 100.0
			float hi = base[i] * (100 + varPct) / 100.0
			if lo < 0.0
				lo = 0.0
			endif
			if hi > 1.0
				hi = 1.0
			endif
			result[i] = Utility.RandomFloat(lo, hi)
		endif
		i += 1
	endwhile

	;modifiers 16-29 (base values pass through unless an override claims them)
	i = 16
	while i <= 29
		if MFEEAddAhegao
			if i == 27
				result[i] = base[i] ;look up is driven separately via SetModifier
			else
				result[i] = 0.0
			endif
			i += 1
		elseif brokenface
			result[i] = BrokenOverrideF[i]
			i += 1
		elseif cowgirl && i == 24
			result[24] = 1.0 ;look downwards if riding
			result[25] = base[25]
			result[26] = base[26]
			result[27] = base[27]
			i = 28
		elseif doggy && i == 24
			result[24] = base[24]
			result[25] = base[25]
			result[26] = base[26]
			result[27] = base[27]
			result[lookdirection + 16] = 1.0
			i = 28
		else
			result[i] = base[i]
			i += 1
		endif
	endwhile

	result[30] = base[30]
	if !MFEEAddAhegao && brokenface ;match indices 16-29, which use brokenface (IsBroken is always false in this port)
		result[31] = BrokenOverrideF[31]
	else
		result[31] = base[31]
	endif

	return result
EndFunction

Function EnsurePhaseCache()
	if CachedLabelGroup == LabelGroup && CachedVariance
		if !CacheUsedFallback || CacheLoadedIntense == Isintense()
			return
		endif
	endif

	CacheUsedFallback = false
	CacheLoadedIntense = Isintense()
	if !CachedVariance
		CachedVariance = new int[5]
	endif

	string fallbackExpr = "grunt"
	if CacheLoadedIntense
		fallbackExpr = "intensegrunt"
	endif

	int p = 1
	while p <= 5
		string lookupkey = LabelGroup + p
		string[] arr = papyrusutil.stringsplit(JsonUtil.GetStringValue(ExpressionsFile, lookupkey, ""), ",")
		if arr.length < 33
			printdebug(" Expressions : " + lookupkey + " missing/malformed in " + ExpressionsFile + " (" + arr.length + " items). Falling back to generic " + fallbackExpr + " face.")
			lookupkey = Role + fallbackExpr + ExpressionGroup + p
			arr = papyrusutil.stringsplit(JsonUtil.GetStringValue(ExpressionsFile, lookupkey, ""), ",")
			CacheUsedFallback = true
		endif
		if arr.length < 33
			printdebug(" Expressions : fallback " + lookupkey + " also missing in " + ExpressionsFile + ".")
			CachedVariance[p - 1] = -1
		else
			CachedVariance[p - 1] = arr[32] as int
			if p == 1
				CachedPhase1 = ConvertPresetToFloats(arr)
			elseif p == 2
				CachedPhase2 = ConvertPresetToFloats(arr)
			elseif p == 3
				CachedPhase3 = ConvertPresetToFloats(arr)
			elseif p == 4
				CachedPhase4 = ConvertPresetToFloats(arr)
			else
				CachedPhase5 = ConvertPresetToFloats(arr)
			endif
		endif
		p += 1
	endwhile

	CachedLabelGroup = LabelGroup
EndFunction

Float[] Function GetCachedPhase(int p)
	;read-only: callers must never write into the returned array
	if p == 1
		return CachedPhase1
	elseif p == 2
		return CachedPhase2
	elseif p == 3
		return CachedPhase3
	elseif p == 4
		return CachedPhase4
	endif
	return CachedPhase5
EndFunction

Function BuildTongueHold()
	;the mouth held open for a tongue is the tongueoutphonemeoverride preset (per-actor
	;expressions JSON): every NON-ZERO phoneme channel (0-15) is forced to its value while a
	;tongue is out, zero channels are left to the underlying face. Compacted here so the
	;per-sub-tick apply only touches the channels that matter (6 by default). A preset with
	;no open-mouth channel (key missing from an old/edited JSON) falls back to SexLab's own
	;open mouth (sslBaseExpression.OpenMouth: 0/1=75, 5/6/7=100, 9=68 - the shape this used
	;to hardcode), so a tongue never pokes through a closed mouth. A custom shape should keep
	;BigAah (1) at 40+ or Aah (0) at 60+: below that SexLab P+'s IsMouthOpen reads the mouth
	;as closed and re-applies its own shape over ours, and the jaw gate
	;(tonguemouthopenthreshold) retracts the tongue once the widest jaw channel is under it.
	TongueHoldIds = new int[16]
	TongueHoldVals = new int[16]
	TongueHoldCount = 0
	int n = 0
	if TongueOutOverrideF
		n = TongueOutOverrideF.Length
	endif
	int i = 0
	while i < 16 && i < n
		if TongueOutOverrideF[i] > 0.0
			TongueHoldIds[TongueHoldCount] = i
			TongueHoldVals[TongueHoldCount] = (TongueOutOverrideF[i] * 100.0 + 0.5) as int
			TongueHoldCount += 1
		endif
		i += 1
	endwhile
	if TongueHoldCount == 0
		TongueHoldIds[0] = 0
		TongueHoldVals[0] = 75
		TongueHoldIds[1] = 1
		TongueHoldVals[1] = 75
		TongueHoldIds[2] = 5
		TongueHoldVals[2] = 100
		TongueHoldIds[3] = 6
		TongueHoldVals[3] = 100
		TongueHoldIds[4] = 7
		TongueHoldVals[4] = 100
		TongueHoldIds[5] = 9
		TongueHoldVals[5] = 68
		TongueHoldCount = 6
	endif
	printdebug("tongue hold channels : " + TongueHoldCount)
EndFunction

Float[] Function ConvertPresetToFloats(String[] values)
	float[] result = new float[32]
	int srclen = values.length
	int i = 0
	while i < 32
		if i >= srclen || !values[i]
			result[i] = 0.0
		elseif i == 30
			result[i] = values[i] as float
		else
			result[i] = (values[i] as float) / 100.0
		endif
		i += 1
	endwhile
	return result
EndFunction

Float Function GetMeasuredMouthOpen()
	;max of the mouth-opening phonemes, 0.0-1.0, or -1.0 when unreadable: an
	;all-zero reading is indistinguishable from a failed native read, so 0 is
	;treated as unknown too - callers must fail open on -1.0
	int best = MfgConsoleFunc.GetPhoneme(actorref, 0)
	int p = MfgConsoleFunc.GetPhoneme(actorref, 1)
	if p > best
		best = p
	endif
	p = MfgConsoleFunc.GetPhoneme(actorref, 5)
	if p > best
		best = p
	endif
	p = MfgConsoleFunc.GetPhoneme(actorref, 6)
	if p > best
		best = p
	endif
	p = MfgConsoleFunc.GetPhoneme(actorref, 7)
	if p > best
		best = p
	endif
	p = MfgConsoleFunc.GetPhoneme(actorref, 9)
	if p > best
		best = p
	endif
	if best <= 0
		return -1.0
	endif
	if best > 100
		best = 100
	endif
	return best / 100.0
EndFunction

int TongueClosedTicks = 0
bool TongueGateBlocked = false
float TongueConditionLastTrue = 0.0 ;real time a tongue condition last held (retract-grace anchor)

Function UpdateTongueJawGate()
	if TongueGateBlocked
		;a tongue roll was suppressed by the jaw gate - the labels (and the
		;winning chance roll) still stand, so retry now that the face moved on
		TongueGateBlocked = false
		printdebug("Tongue jaw gate: retrying suppressed tongue")
		AddTongue()
		return
	endif

	if !(MFEEAddTongue || EquippedTongue())
		TongueClosedTicks = 0
		return
	endif

	float openness = GetMeasuredMouthOpen()
	if openness >= 0.0 && openness < tonguemouthopenthreshold
		;require two consecutive confident readings (~2s apart, past any smooth
		;transition) before stripping the tongue, to avoid churn on a stale read
		TongueClosedTicks += 1
		if TongueClosedTicks >= 2
			printdebug("Tongue jaw gate: mouth measured closed twice (" + openness + "), removing tongue.")
			RemoveTongue()
			TongueClosedTicks = 0
		endif
	else
		TongueClosedTicks = 0
	endif
EndFunction


;-------------------------------Hentairim Expressions Functions START---------------------------------
function RemoveExpressions()
	ApplyFaceMouthOwnership(false) ;release any lipsync block we placed
	resetexpressions()
	RemoveTongue()
	CleanupTongueItem()
	Spell ExpressionsSpell = Game.GetFormFromFile(0x800, "SLOVE.esp") as Spell
	actorref.RemoveSpell(ExpressionsSpell)
EndFunction

string ExpressionGroup = "a"
String MasksFile  = "SLOVE/Masks.json"
String ExpressionsFile = ""

String[] Masks
String[] Maskslots
string[] exclude
int lookdirection = 9

bool IsPlayer
int Gender ;sexlab.GetGender: 0 male, 1 female, 2/3 creature - must NOT be bool
actor playerref
int enabletongue
int fhutonguetype
int removetongueonblowjob
int cunusetongue
int enableahegao
int chancetostickouttongueduringintense
int chancetostickouttongueduringattacking
int enableprintdebug
Float pcnonintenseexpressionupdateinseconds
Float pcintenseexpressionupdateinseconds
Float npcnonintenseexpressionupdateinseconds
Float npcintenseexpressionupdateinseconds

Function InitializeConfigandForms()
	printdebug("------------------Initialize Hentai Expressions Configs and Forms Start-------------------------")
	playerref = game.getplayer()
	IsPlayer = actorref == playerref
	Gender = sexlab.GetGender(ActorRef)
	HasInteractions = SLOVE_Utils.HasInteractionAPI() ;once per scene - it cannot change while the game runs

	;seed the SLS ahegao state in case it's already active when this instance starts.
	;Gated on SL Survival actually being loaded: the _SLS_IsAhegaoing StorageUtil key
	;lives in the co-save and outlives an SLS uninstall (or a crash mid-ahegao) - a
	;stale 1 would pause expressions AND make resetexpressions() skip the scene-end
	;face reset on every scene from then on (permanently stuck faces)
	if IsPlayer
		SLSAhegaoActive = SLOVE_Utils.isDependencyReady("SL Survival.esp") && StorageUtil.GetIntValue(None, "_SLS_IsAhegaoing", 0) == 1
	endif

	if IsPlayer
		ExpressionsFile = "SLOVE/PCExpressions.json"
	elseif gender == 0	;Male
		ExpressionsFile = "SLOVE/MaleExpressions.json"
	elseif gender == 1	;female
		ExpressionsFile ="SLOVE/FemaleExpressions.json"
	endif

	BlowjobOverrideF = ConvertPresetToFloats(papyrusutil.stringsplit(JsonUtil.GetStringValue(ExpressionsFile,"blowjobphonemeoverride","") ,","))
	BrokenOverrideF = ConvertPresetToFloats(papyrusutil.stringsplit(JsonUtil.GetStringValue(ExpressionsFile,"brokenmodifieroverride","") ,","))
	TongueOutOverrideF = ConvertPresetToFloats(papyrusutil.stringsplit(JsonUtil.GetStringValue(ExpressionsFile,"tongueoutphonemeoverride","") ,","))
	BuildTongueHold()
	KisOverrideF = ConvertPresetToFloats(papyrusutil.stringsplit(JsonUtil.GetStringValue(ExpressionsFile,"kisphonemeoverride","") ,","))
	CunOverrideF = ConvertPresetToFloats(papyrusutil.stringsplit(JsonUtil.GetStringValue(ExpressionsFile,"cunphonemeoverride","") ,","))
	CachedLabelGroup = "" ;presets may have changed - force a phase cache reload
	Masks = papyrusutil.stringsplit(JsonUtil.GetStringValue(MasksFile,"masks","") ,",")
	Maskslots = papyrusutil.stringsplit(JsonUtil.GetStringValue(MasksFile,"maskslots","") ,",")
	exclude = papyrusutil.stringsplit(JsonUtil.GetStringValue(MasksFile,"exclude","") ,",")
	enabletongue =  SLOVE_Config.GetInt("expressions.enabletongue", 1)
	fhutonguetype = SLOVE_Config.GetInt("expressions.tonguetype", 1) ;config key renamed to tonguetype; the var keeps its FHU* name for save-compat
	removetongueonblowjob = SLOVE_Config.GetInt("expressions.removetongueonblowjob", 1)
	cunusetongue = SLOVE_Config.GetInt("expressions.cunusetongue", 1)
	enableahegao = SLOVE_Config.GetInt("expressions.enableahegao", 1)
	chancetostickouttongueduringintense = SLOVE_Config.GetInt("expressions.chancetostickouttongueduringintense", 5)
	chancetostickouttongueduringattacking = SLOVE_Config.GetInt("expressions.chancetostickouttongueduringattacking", 2)
	enableprintdebug = SLOVE_Config.GetInt("expressions.printdebug", 0)

	enablebreathing = SLOVE_Config.GetInt("expressions.enablebreathing", 1)
	breathingupdateinseconds = SLOVE_Config.GetFloat("expressions.breathingupdateinseconds", 0.55)
	tonguemouthopenthreshold = SLOVE_Config.GetFloat("expressions.tonguemouthopenthreshold", 0.4)
	tongueretractgraceseconds = SLOVE_Config.GetFloat("expressions.tongueretractgraceseconds", 2.0)
	pcnonintenseexpressionupdateinseconds = SLOVE_Config.GetFloat("expressions.pcnonintenseexpressionupdateinseconds", 2.1)
	pcintenseexpressionupdateinseconds = SLOVE_Config.GetFloat("expressions.pcintenseexpressionupdateinseconds", 1.6)
	npcnonintenseexpressionupdateinseconds = SLOVE_Config.GetFloat("expressions.npcnonintenseexpressionupdateinseconds", 2.1)
	npcintenseexpressionupdateinseconds = SLOVE_Config.GetFloat("expressions.npcintenseexpressionupdateinseconds", 1.6)
	smoothspeed = SLOVE_Config.GetFloat("expressions.smoothspeed", 0.75)
	;PPA's master switch for its face presets sits in its own config; with it off nothing
	;would open the mouth, so keep ours. A missing file or key reads as PPA's default (on)
	YieldMouthToPPA = SLOVE_Config.GetInt("expressions.ppadrivesmouth", 1) == 1 && TomlUtil.GetBool("SKSE/Plugins/accurate-penetration.toml", "General.EnableExpressionSystem", true)
	;floors, the menu sliders' minimums: each of these re-arms the update loop, so a
	;hand-edited zero would run a full pass every frame (breathing 0 still means off)
	if pcnonintenseexpressionupdateinseconds < 0.5
		pcnonintenseexpressionupdateinseconds = 0.5
	endif
	if pcintenseexpressionupdateinseconds < 0.5
		pcintenseexpressionupdateinseconds = 0.5
	endif
	if npcnonintenseexpressionupdateinseconds < 0.5
		npcnonintenseexpressionupdateinseconds = 0.5
	endif
	if npcintenseexpressionupdateinseconds < 0.5
		npcintenseexpressionupdateinseconds = 0.5
	endif
	if breathingupdateinseconds > 0.0 && breathingupdateinseconds < 0.2
		breathingupdateinseconds = 0.2
	endif
	if smoothspeed < 0.0 ;the menu's minimum: 0 writes the face at once (Mfg Fix NG leaves smooth mode)
		smoothspeed = 0.0
	endif

	printdebug("enabletongue : " +enabletongue)
	printdebug("fhutonguetype : " +fhutonguetype)
	printdebug("removetongueonblowjob : " +removetongueonblowjob)
	printdebug("cunusetongue : " + cunusetongue)
	printdebug("enableahegao : "+enableahegao)
	printdebug("chancetostickouttongueduringintense : "+chancetostickouttongueduringintense)
	printdebug("chancetostickouttongueduringattacking : "+chancetostickouttongueduringattacking)
	printdebug("enableprintdebug : "+enableprintdebug)
	printdebug("enablebreathing : "+enablebreathing)
	printdebug("breathingupdateinseconds : "+breathingupdateinseconds)
	printdebug("tonguemouthopenthreshold : "+tonguemouthopenthreshold)
	printdebug("smoothspeed : "+smoothspeed)
	printdebug("ppadrivesmouth (and PPA expressions on) : "+YieldMouthToPPA)
	printdebug("pcnonintenseexpressionupdateinseconds : "+pcnonintenseexpressionupdateinseconds)
	printdebug("pcintenseexpressionupdateinseconds : "+pcintenseexpressionupdateinseconds)
	printdebug("npcnonintenseexpressionupdateinseconds : "+npcnonintenseexpressionupdateinseconds)
	printdebug("npcintenseexpressionupdateinseconds : "+npcintenseexpressionupdateinseconds)

	LoadAhegaoItems()
	LoadAhegaoStorageKeys()
	InitializeAddNPCTongue()
	printdebug("------------------Initialize Hentai Expressions Configs and Forms END-------------------------")
endfunction

Function ResetHentaiExpressionGroup()
	int type
	Type = Utility.Randomint(1,3)
	if type == 1
		ExpressionGroup = "a"
	elseif type == 2
		ExpressionGroup = "b"
	elseif type == 3
		ExpressionGroup = "c"
	endif

	lookdirection = utility.Randomint(8,10)
	CachedLabelGroup = "" ;group letter is part of the cache key - force reload
endfunction


Bool Function EquippedTongue()
	;semantic: a tongue is visibly OUT via worn armor. The tongue is equipped
	;on demand (worn = shown), so ANY of SLO VE's ten counts, the rolled one or
	;another, via their shared worn slot (44). Another mod's tongue armor is not
	;one of them: Fill Her Up's are other forms on slot 55
	if FHUTongueShown
		return true
	endif
	;a mid-scene script re-init resets FHUTongueShown (and FHUTongueSlotMask) while the
	;armor is still worn - this per-actor StorageUtil flag survives that, so the re-inited
	;instance still sees the tongue and AddTongue does NOT equip a SECOND one. Set in
	;AddTongue; cleared on removal, scene-end (CleanupTongueItem/RemoveTongueItems) and
	;game load (Director ReconcileSceneOnLoad).
	if StorageUtil.GetIntValue(actorref, "SLOVE_TongueEquipped", 0) == 1
		return true
	endif
	if FHUTongueSlotMask == 0
		return false
	endif
	Form worn = actorref.GetWornForm(FHUTongueSlotMask)
	if !worn
		return false
	endif
	int i = 0
	while i < 10
		if worn == FHUAllTongues[i]
			return true
		endif
		i += 1
	endwhile
	return false
EndFunction

;Set SexLab's ForceOpenMouth on this actor's alias DIRECTLY via its own thread.
;SexLab.OpenMouth() sets that flag by walking ThreadSlots with FindSlot, which does
;NOT resolve for some NPCs (observed: the penetrated partner) - so the flag never
;sticks and SexLab's RefreshExpressionEx closes that actor's mouth every ~1s, clipping
;the tongue. Going through CurrentThread (the actor's real thread) is reliable. SLO VE
;already drives BigAah open each pass; the flag just stops SexLab from closing it. The
;flag auto-clears when SexLab wipes the alias at scene end. P+ only (sslThreadModel).
Function SetSexLabForceOpenMouth(Actor akActor, bool abForce)
	sslThreadModel model = CurrentThread as sslThreadModel
	if model
		sslActorAlias slAlias = model.ActorAlias(akActor)
		if slAlias
			slAlias.ForceOpenMouth = abForce
		else
			SexLab.OpenMouth(akActor) ;alias not resolvable - fall back to the walk
		endif
	endif
EndFunction

Function OpenMouth(Actor act)
	;the tongue hold: the tongueoutphonemeoverride preset's non-zero phonemes (see
	;BuildTongueHold; default = SexLab's open mouth, matching sslBaseExpression.OpenMouth /
	;IsMouthOpen). Only those channels are set - no per-call array alloc, the zero channels
	;stay as they are (a NiNode wipe already zeroed them). Called every sub-tick per
	;tongue-wearer, so cheap.
	if TongueHoldCount == 0 ;instance resumed from a save made before the hold list existed
		BuildTongueHold()
	endif
	int holdIdx = 0
	while holdIdx < TongueHoldCount
		SmoothSetPhoneme(act, TongueHoldIds[holdIdx], TongueHoldVals[holdIdx])
		holdIdx += 1
	endwhile
EndFunction

Function SmoothSetPhoneme(Actor act, Int id, Int str_dest, float modifier = 1.0) global
	str_dest = (str_dest * modifier) as Int
	id = PapyrusUtil.ClampInt(id, 0, 15)
	MfgConsoleFuncExt.SetPhoneme(act,id,str_dest, 1)
EndFunction

Function AddTongue()

	;one mask scan per call: WearingMask walks worn slots with externals, and a
	;printdebug ARGUMENT is evaluated even when debug is off - the old code built
	;the debug string (scanning once) and then scanned again in the gate below
	Armor wornMask = WearingMask(actorref)
	if enableprintdebug == 1
		printdebug("AddTongue: Starting. MFEEAddAhegao=" + MFEEAddAhegao + " WearingMask=" + (wornMask != none) + " IsSuckingoffOther=" + IsSuckingoffOther() + " MouthOccupiedByPenis=" + MouthOccupiedByPenis() + " EnableTongue=" + EnableTongue + " HasDeviousGag=" + HasDeviousGag(actorref) + " IsUnconcious=" + IsUnconcious() + " EquippedTongue=" + EquippedTongue())
	endif

	if MFEEAddAhegao || wornMask != none || MouthOccupiedByPenis() || EnableTongue != 1 || HasDeviousGag(actorref) || IsUnconcious() || EquippedTongue()
		printdebug("AddTongue: Conditions blocked tongue, exiting early.")
		return
	endif

	;another mod's MFEE tongue-out or ahegao is painted on this face: ours would be a
	;second tongue
	if ForeignMFEETongue()
		printdebug("AddTongue: another mod's MFEE tongue or ahegao is painted - leaving ours off.")
		return
	endif

	;jaw gate: don't show a tongue through closed lips. Only a confidently-low
	;nonzero reading blocks (unreadable/zero fails open); a blocked roll is
	;retried by UpdateTongueJawGate on the next full pass
	float openness = GetMeasuredMouthOpen()
	if openness >= 0.0 && openness < tonguemouthopenthreshold
		printdebug("AddTongue: mouth not open enough (" + openness + "), deferring tongue.")
		TongueGateBlocked = true
		return
	endif

	if HasMFEE && EnabledMFEETongue == 1
		printdebug("AddTongue: Using MFEE tongue expression.")
		MFEEAddTongue = true
	else
		if FHUTongueTypeArmor
			printdebug("AddTongue: Equipping FHUTongueTypeArmor=" + FHUTongueTypeArmor)
			;show = plain EquipItem, which auto-adds the armor when the actor
			;does not already carry it and equips it in the SAME step. The item
			;never sits UNEQUIPPED in inventory, so the NPC outfit AI has no loose
			;wearable to redress over (the AhegaoTongues model). This replaces the
			;old presex bulk pre-add - ten loose armors dumped into the strip
			;window was the redress trigger. Requires the tongue armors to be
			;Playable: EquipItem is a silent no-op on the PLAYER for NonPlayable
			;items (that was the whole reason the old path used EquipItemEx).
			actorref.EquipItem(FHUTongueTypeArmor, true, true) ;abPreventRemoval, abSilent
			if IsPlayer && Game.GetCameraState() == 3
				;free camera (SexLab scenes): EquipItem alone does NOT render the tongue
				;on the PLAYER (the freecam subject) - force a node rebuild (SLS's fix).
				;QueueNiNodeUpdate zeroes the MFG phonemes (closes the mouth), so snapshot
				;the two mouth channels SLO VE owns (0 aah / 1 BigAah) and restore them
				;right after - the deferred rebuild then picks up the restored open mouth
				;(AhegaoTongues restorePlayerFace pattern), so the tongue doesn't clip.
				int aahSnap = MfgConsoleFunc.GetPhoneme(actorref, 0)
				int bigAahSnap = MfgConsoleFunc.GetPhoneme(actorref, 1)
				actorref.QueueNiNodeUpdate()
				if aahSnap >= 0
					MfgConsoleFunc.SetPhoneme(actorref, 0, aahSnap)
				endif
				if bigAahSnap >= 0
					MfgConsoleFunc.SetPhoneme(actorref, 1, bigAahSnap)
				endif
			else 
				OpenMouth(actorref)
			endif
			FHUTongueShown = true
			StorageUtil.SetIntValue(actorref, "SLOVE_TongueEquipped", 1)
		else
			printdebug("AddTongue: FHUTongueTypeArmor not defined (tongue disabled or not rolled), skipping equip.")
		endif
	endif
	if MFEEAddTongue || FHUTongueShown
		;the tongue now owns the open mouth - block this actor's voice lipsync RIGHT
		;NOW (not a full pass later), so a moan can't flap the jaw shut under the
		;tongue. That flap otherwise both clips the tongue AND trips the jaw gate
		;into removing it -> the equip/unequip churn. FullExpressionPass keeps this
		;asserted (tonguearmorworn) and releases it when the tongue is gone.
		ApplyFaceMouthOwnership(true)
		;SexLab's RefreshExpressionEx CLOSES this actor's mouth every ~1s unless its alias
		;ForceOpenMouth flag is set - set it directly (see SetSexLabForceOpenMouth for why
		;not SexLab.OpenMouth). Cleared in RemoveTongue. (P+ only.)
		SetSexLabForceOpenMouth(actorref, true)
	endif
EndFunction

Function RemoveTongue()

	if HasMFEE && MFEEAddTongue
		MFEEAddTongue = false
		;clearing the flag only stops re-asserting the tongue - the painted MFEE
		;morphs persist until scene-end RevertExpression, so retract them now
		;(blowjob, jaw gate and the ahegao yields all expect it actually gone)
		MuFacialExpressionExtended.SetExpressionByNumber(actorref, 8, 0, 0) ;tongue out
		MuFacialExpressionExtended.SetExpressionByNumber(actorref, 8, 2, 0) ;tongue down
	else
		;key off the flag too, not just FHUTongueShown: a mid-scene re-init resets
		;FHUTongueShown while the armor is still worn, and we must still unequip + clear
		if FHUTongueShown || StorageUtil.GetIntValue(actorref, "SLOVE_TongueEquipped", 0) == 1
			;hide = plain UnequipItem: equipment traffic on a carried item does
			;not wake the NPC outfit AI (only inventory ADDs do). The item stays
			;in inventory until scene end (RemoveTongueItems), so a later AddTongue
			;re-equips with no fresh add. CleanupTongueItem is the scene-end backstop
			if FHUTongueTypeArmor && actorref.IsEquipped(FHUTongueTypeArmor)
				actorref.UnequipItem(FHUTongueTypeArmor, false, true) ;armors are Playable now - plain unequip works on the player too
			endif
			FHUTongueShown = false
			StorageUtil.SetIntValue(actorref, "SLOVE_TongueEquipped", 0)
		endif
	endif
	SetSexLabForceOpenMouth(actorref, false) ;release the hold set when the tongue was shown
	HoldMouthOpenTick = false ;stop BreathePass re-opening the mouth once the tongue is gone (the flag is only recomputed on the full-pass main path, which has early returns)
endfunction

;scene-end teardown for the FHU tongue: unequip our worn variant only. The
;item REMOVAL is the Director's job (RemoveTongueItems in DirectorEndScene) -
;the tongues must not persist between scenes, and at scene end the inventory
;traffic is harmless (the actors are redressing anyway)
Function CleanupTongueItem()
	FHUTongueShown = false
	StorageUtil.SetIntValue(actorref, "SLOVE_TongueEquipped", 0)
	if FHUTongueTypeArmor && actorref.IsEquipped(FHUTongueTypeArmor)
		actorref.UnequipItem(FHUTongueTypeArmor, false, true) ;armors are Playable now - plain unequip works on the player too
	endif
	;NPC-ONLY scenes never reach the Director's RemoveTongueItems sweep
	;(DirectorEndScene is the player-scene path), so the tongue auto-added by
	;EquipItem stayed in the NPC's inventory - and the outfit AI re-equips a
	;loose PLAYABLE armor at its next redress/reload: a tongue through a closed
	;chin, surviving save/load. Strip every variant here for non-player actors;
	;the player's pre-add stays the Director's job (and Director scenes just
	;find nothing left to remove for partners)
	if actorref != Game.GetPlayer()
		int ti = 0
		while ti < 10
			;SLOVE_Tongue{ti+1}Armor = 0x000813 + ti (same ids as RemoveTongueItems)
			Form tongueItem = Game.GetFormFromFile(0x000813 + ti, "SLOVE.esp")
			if tongueItem
				int tcnt = actorref.GetItemCount(tongueItem)
				if tcnt > 0
					actorref.RemoveItem(tongueItem, tcnt, abSilent = true)
				endif
			endif
			ti += 1
		endwhile
	endif
	SetSexLabForceOpenMouth(actorref, false) ;release the hold at scene end
	HoldMouthOpenTick = false
endfunction

;=====================================================================
;SAVE-COMPAT ONLY - do NOT call these from new code, do NOT delete them.
;These three functions are kept BYTE-IDENTICAL to the old node-toggle build
;purely so a save made on that build can restore a suspended call stack parked
;inside them (WaitForTongueNode/EquipTongueBase contain Utility.Wait). Deleting
;a function that a save has a live/suspended stack in makes that save fail to
;load. New scenes never reach these (EquipTongueBase is no longer called from
;PerformInitialization); the tongue is driven by presex preload + EquipItemEx.
;=====================================================================

;Equip the rolled FHU tongue ONCE at scene start and park it hidden. All
;mid-scene show/hide is then a PO3 node-visibility toggle with zero
;inventory/equip traffic - the NPC outfit AI (which re-dresses stripped NPCs
;on inventory changes) never wakes up mid-scene.
Function EquipTongueBase()
	FHUTongueShown = false
	if !FHUTongueTypeArmor || FHUTongueNodeName == ""
		return
	endif
	if HasMFEE && EnabledMFEETongue == 1
		return ;MFEE tongue is a morph, the armor is never used
	endif
	bool addedNow = false
	if actorref.GetItemCount(FHUTongueTypeArmor) == 0
		actorref.AddItem(FHUTongueTypeArmor, abSilent = true)
		addedNow = true
	endif
	actorref.EquipItem(FHUTongueTypeArmor, true, true) ;abPreventRemoval - SexLab strapon pattern
	WaitForTongueNode()
	HideTongueNode()
	if enableprintdebug == 1
		printdebug("EquipTongueBase: added=" + addedNow + " equipped=" + actorref.IsEquipped(FHUTongueTypeArmor) + " node(" + FHUTongueNodeName + ")=" + NetImmerse.HasNode(actorref, FHUTongueNodeName, false))
	endif
	if addedNow && !isplayer
		;the AddItem inventory change can wake the NPC outfit AI (redress) - ask
		;SexLab to re-strip with the scene's own settings. Re-stripped gear is
		;merged into the alias equipment list, so it comes back at scene end;
		;the tongue survives the strip (NonPlayable items are never stripped).
		;Only ever fires on the actor's FIRST tongue scene: the item stays in
		;the inventory across scenes now
		sslThreadModel model = CurrentThread as sslThreadModel
		if model
			sslActorAlias slAlias = model.ActorAlias(actorref)
			if slAlias
				slAlias.Strip()
				;Strip() queues a NiNode rebuild - the rebuilt tongue node spawns
				;visible, so park it again
				WaitForTongueNode()
				HideTongueNode()
				printdebug("EquipTongueBase: post-add re-strip done")
			endif
		endif
	endif
EndFunction

;3D attach after EquipItem (and rebuilds after QueueNiNodeUpdate) is async -
;wait for the tongue shape to exist before toggling it (up to ~1.5s)
Function WaitForTongueNode()
	int tries = 0
	while tries < 15 && !NetImmerse.HasNode(actorref, FHUTongueNodeName, false)
		Utility.Wait(0.1)
		tries += 1
	endwhile
EndFunction

;hidden-flag re-assert lives in its own helper: also called per gate tick while
;parked, because an actor 3D rebuild (armor swap, RaceMenu) resets node flags
Function HideTongueNode()
	if FHUTongueNodeName != "" && FHUTongueTypeArmor && actorref.IsEquipped(FHUTongueTypeArmor)
		PO3_SKSEFunctions.ToggleChildNode(actorref, FHUTongueNodeName, true)
	endif
endfunction

;The oral-tongue trigger: authored LABEL or live physics - either qualifies.
; - label:   CUN (cunnilingus, per-stage/per-actor) - reliable on its own, and
;            what the classic build uses alone. Physics-only proved too narrow:
;            the proximity flags need the mouth exactly at the target, so
;            misaligned animations never fired a tongue at all.
; - physics: f[17] aOral (mouth licking/sucking a crotch) or f[15] aLickingShaft
;            (mouth licking a shaft) - the per-actor GIVER flags, live per SLPP
;            update. More precise than the label (identifies the giver directly;
;            the receiver carries pOral/f[18], never these), so it adds coverage
;            for lick acts the labels missed - but stays gated by
;            SceneTagLickScene so a stray flag can't fire in an unrelated scene.
;            Indices are SexLab P+ 2.19's InterType order (27 flags).
;P+ 2.19+ only - an older P+ and classic SexLab have no GetInteractionFlags and
;stay on the label (InteractionsLive).
Bool Function IsOralTongueActive()
	if IsCunnilingus()
		return true
	endif
	;rim branch: the collision detector knows crotches, not anuses, so a rimjob can
	;never fire the physics flags below - it is authored-data only. An explicit RIM
	;oral code always qualifies (any sex - it names this actor as the licker). In a
	;rim-TAGGED scene without per-actor codes, the converted DBs stand in KIS for the
	;rim lick on BOTH positions, so gate the heuristic to females: in Billyy's MF rim
	;content the female is always the rimmer, and this keeps the tongue off the male
	;receiver (who carries the same KIS). FF rim scenes may tongue both - both lick.
	if OralLabel == "RIM"
		return true
	endif
	if SceneTagRimScene && Gender == 1 && OralLabel == "KIS"
		return true
	endif
	if !SceneTagLickScene
		return false
	endif
	if !InteractionsLive()
		return false
	endif
	bool[] f = CurrentThread.GetInteractionFlags(actorref)
	if f.Length < 27
		return false
	endif
	if !(f[17] || f[15]) ;aOral (mouth on a crotch) / aLickingShaft
		return false
	endif
	;aOral/aLickingShaft fire on a PENIS too, so an MF scene tagged BOTH "cunnilingus" and
	;"blowjob" (observed: scene 70xybo0o) gave the blowjob-giver a tongue over a dick. Suppress
	;the lick tongue ONLY when the oral partner is POSITIVELY male (a penis in the mouth). A
	;female OR an unresolved partner keeps the tongue: FF cunnilingus is the common case and
	;must never lose its tongue to a failed partner lookup (seen returning none more often
	;in no-penis geometry on P+ 2.18). The CUN-label path above already covers label-detected
	;cunnilingus. Net effect vs the old code: same tongue as before, minus a confirmed dick.
	Actor oralReceiver = OralReceiver()
	if oralReceiver && MasterScript.HasPenis(oralReceiver) ;positively has a penis -> penis in mouth
		return false
	endif
	return true
endfunction

;The crotch THIS actor's mouth is on (oral giver -> receiver). P+ only; its SEX separates
;cunnilingus (female) from a blowjob (a penis in the mouth, male), which a scene-level lick
;tag cannot when an MF scene carries both "cunnilingus" and "blowjob" tags. None if unresolved.
;Callers ask the Director's HasPenis about it, not legacy GetGender: GetGender returns
;the actor base sex, so a futa read as female and her blowjob as cunnilingus.
Actor Function OralReceiver()
	if !InteractionsLive()
		return none
	endif
	return CurrentThread.GetPartnerByInteractionType(actorref, 17) ;aOral: whom actorref licks/sucks
EndFunction

;True when this actor's scene has live contact data this build can read: SexLab P+
;2.19 or newer AND its detector registered for the thread. The version answer comes
;FIRST - the interaction calls above do not exist on an older P+ (see
;SLOVE_Utils.HasInteractionAPI; HasInteractions is that probe, taken at init).
;False = the tongue is timed by the authored labels alone.
bool Function InteractionsLive()
	return HasInteractions && CurrentThread != none && CurrentThread.IsInteractionRegistered()
EndFunction

Function unequipmask(actor char)
	Armor Mask = wearingmask(char)
	if Mask
		char.unEquipItem(Mask, abSilent=true)
	endif

endfunction

Armor Function WearingMask(actor char)
	if Maskslots.length == 0
		return none
	endif

	int slotlength = Maskslots.length
	int slotindex = 0
	int masklength = Masks.length
	int maskindex = 0
	int excludelength = exclude.length
	int excludeindex = 0
	Armor Mask
	Armor WearingMask = none
	string Maskname

	while slotindex < slotlength
		Mask = char.GetWornForm(Armor.GetMaskForSlot(Maskslots[slotindex] as int)) as armor
		if Mask
			Maskname = Mask.getname()
		else
			Maskname = ""
		endif
		excludeindex = 0
		maskindex = 0

		;check to see if its excluded opened Mask
		;(read the EXCLUDE list - this indexed Masks[] by the exclude counter since
		;Hentairim, so the exclusion feature never actually worked)
		while excludeindex < excludelength
			if stringutil.find(Maskname ,exclude[excludeindex]) > -1
				maskindex = 100
				excludeindex = 100
			endif
			excludeindex += 1
		endwhile

		;check to see if its wearing mask
		while maskindex < masklength
			if stringutil.find(Maskname ,Masks[maskindex]) > -1
				WearingMask = Mask
				maskindex = 100
				slotindex = 100
			endif
			maskindex += 1
		endwhile

		slotindex += 1
	endwhile
	printdebug("Wearing Mask :" + WearingMask)
	return WearingMask
endfunction

Bool Function HasDeviousGag(Actor char)
	;same gag source as SLOVE_Voice: the Director's IsWearingGag (AudioUtil GagState -
	;DD keyword families + [gag].items markers), so face and voice always agree on
	;"gagged". The old check here saw only the DD-Integration gag magic effect.
	return MasterScript.IsWearingGag(char)
EndFunction

;-----------------------External ahegao-item detection-----------------------

;Resolve expressions.ahegaoitems - a comma-separated list of "Plugin.esp|FormID"
;(hex local form id, 0x optional; plugin names may contain spaces) - into forms
;once at init. WearingAhegaoItem() then polls IsEquipped cheaply each pass.
Function LoadAhegaoItems()
	AhegaoItems = new Form[16]
	AhegaoItemCount = 0
	string raw = SLOVE_Config.GetString("expressions.ahegaoitems", "")
	if raw == ""
		return
	endif
	string[] entries = StringUtil.Split(raw, ",")
	int i = 0
	while i < entries.length && AhegaoItemCount < 16
		string entry = TrimSpaces(entries[i])
		int bar = StringUtil.Find(entry, "|")
		if entry == ""
			;blank entry (e.g. trailing comma) - ignore
		elseif bar <= 0
			printdebug("Ahegao item missing '|' - skipped: " + entry)
		else
			string plugin = TrimSpaces(StringUtil.Substring(entry, 0, bar))
			string idtext = TrimSpaces(StringUtil.Substring(entry, bar + 1))
			if StringUtil.Find(idtext, "0x") == 0
				idtext = StringUtil.Substring(idtext, 2)
			endif
			int fid = ParseHexId(idtext)
			if plugin == "" || fid < 0
				printdebug("Ahegao item has an invalid form id - skipped: " + entry)
			else
				Form f = Game.GetFormFromFile(fid, plugin)
				if f
					AhegaoItems[AhegaoItemCount] = f
					AhegaoItemCount += 1
					printdebug("Ahegao item resolved: " + entry)
				else
					printdebug("Ahegao item not in the load order - skipped: " + entry)
				endif
			endif
		endif
		i += 1
	endwhile
	printdebug("Ahegao items loaded: " + AhegaoItemCount)
EndFunction

;Resolve expressions.ahegaostoragekeys - comma-separated StorageUtil int key
;names. While any key reads > 0 on the actor, another mod is driving its ahegao.
;e.g. the Artsick Ahegao mod sets "TongueOn" per actor while its tongue is on.
Function LoadAhegaoStorageKeys()
	AhegaoStorageKeys = new string[16]
	AhegaoStorageKeyCount = 0
	string raw = SLOVE_Config.GetString("expressions.ahegaostoragekeys", "TongueOn")
	if raw == ""
		return
	endif
	string[] keys = StringUtil.Split(raw, ",")
	int i = 0
	while i < keys.length && AhegaoStorageKeyCount < 16
		string k = TrimSpaces(keys[i])
		if k != ""
			AhegaoStorageKeys[AhegaoStorageKeyCount] = k
			AhegaoStorageKeyCount += 1
		endif
		i += 1
	endwhile
	printdebug("Ahegao storage keys loaded: " + AhegaoStorageKeyCount)
EndFunction

;True while any configured StorageUtil key reads > 0 on this actor. Free when
;none are configured, so it is safe to poll every OnUpdate.
bool Function AhegaoStorageKeyActive()
	if AhegaoStorageKeyCount == 0
		return false
	endif
	int i = 0
	while i < AhegaoStorageKeyCount
		if StorageUtil.GetIntValue(actorref, AhegaoStorageKeys[i], 0) > 0
			return true
		endif
		i += 1
	endwhile
	return false
EndFunction

;Any external ahegao signal on this actor: a worn item form or a StorageUtil key.
bool Function ExternalAhegaoActive()
	return WearingAhegaoItem() || AhegaoStorageKeyActive()
EndFunction

;Another mod has an MFEE tongue on this face: the tongue-out morph (expression 8 /
;morph 0, TongueOut; Up / Down / Left ... only shape it) or a mood ahegao
;(expression 0 / morph 0 MoodAhegao or morph 1 MoodAhegao2; MFEE's own modder example
;paints both), which carries a tongue of its own. What SLO VE paints itself does not
;count: the tongue morph while MFEEAddTongue is set, MoodAhegao while MFEEAddAhegao
;(Erin / Elin) or PaintedVanillaAhegao is; SLO VE never paints MoodAhegao2. Three
;natives at most; nothing to read without MFEE.
bool Function ForeignMFEETongue()
	if !HasMFEE && !HasMFEEVanillaRace
		return false
	endif
	if !MFEEAddTongue && MuFacialExpressionExtended.GetExpressionValueByNumber(actorref, 8, 0) > 0
		return true
	endif
	if !MFEEAddAhegao && !PaintedVanillaAhegao && MuFacialExpressionExtended.GetExpressionValueByNumber(actorref, 0, 0) > 0
		return true
	endif
	return MuFacialExpressionExtended.GetExpressionValueByNumber(actorref, 0, 1) > 0
EndFunction

;Take SLO VE's own MFEE ahegao off, either race; one another mod painted is that
;mod's to clear. Free unless ours is up. The next full pass after a yield paints it
;again if the face still calls for it
Function RetractOwnAhegao()
	if MFEEAddAhegao || PaintedVanillaAhegao
		MFEEAddAhegao = false
		PaintedVanillaAhegao = false
		MuFacialExpressionExtended.SetExpressionByNumber(actorref, 0, 0, 0)
	endif
EndFunction

;True while this actor wears any configured ahegao item. Free when none are
;configured (AhegaoItemCount == 0), so it is safe to poll every OnUpdate.
bool Function WearingAhegaoItem()
	if AhegaoItemCount == 0
		return false
	endif
	int i = 0
	while i < AhegaoItemCount
		if AhegaoItems[i] && actorref.IsEquipped(AhegaoItems[i])
			return true
		endif
		i += 1
	endwhile
	return false
EndFunction

;Parse a hex string (no 0x prefix) to an int. Returns -1 on empty input or any
;non-hex character. Papyrus strings are case-insensitive, so both a-f and A-F
;are accepted regardless of how GetNthChar reports the character's case.
int Function ParseHexId(string s)
	int len = StringUtil.GetLength(s)
	if len == 0
		return -1
	endif
	int result = 0
	int i = 0
	while i < len
		int c = StringUtil.AsOrd(StringUtil.GetNthChar(s, i))
		int d = -1
		if c >= 48 && c <= 57			; 0-9
			d = c - 48
		elseif c >= 97 && c <= 102		; a-f
			d = c - 87
		elseif c >= 65 && c <= 70		; A-F
			d = c - 55
		endif
		if d < 0
			return -1
		endif
		result = result * 16 + d
		i += 1
	endwhile
	return result
EndFunction

;Strip leading/trailing spaces only - internal spaces are preserved so plugin
;names like "Devious Devices - Assets.esm" survive a split on ", ".
string Function TrimSpaces(string s)
	int start = 0
	int last = StringUtil.GetLength(s) - 1
	while start <= last && StringUtil.GetNthChar(s, start) == " "
		start += 1
	endwhile
	while last >= start && StringUtil.GetNthChar(s, last) == " "
		last -= 1
	endwhile
	if last < start
		return ""
	endif
	return StringUtil.Substring(s, start, last - start + 1)
EndFunction


Bool Function IsUnconcious()
	;faint/sleep/necro dead-face (and the tongue/effect gates that read this) apply to
	;the VICTIM only, never the aggressor. position == 0 was wrong - the aggressor can be
	;position 0, so they got the dead face too. IsVictim is set per actorref in
	;HentairimPrepare (SexLab submissive/victim), matching the voice-suppression target.
	;NecroTargetByPosition is the fallback for necro scenes that flag no submissive at all
	;(the FunnyBizness necro pack does this) - it reinstates Hentairim's position-0 rule,
	;but only when nothing is flagged, so the aggressor-at-position-0 case is unaffected.
	return SceneTagFaint && (IsVictim || NecroTargetByPosition(Actorref))
endfunction

;See SLOVE_Voice.NecroTargetByPosition: victim-flag-independent target ID for necro/faint
;scenes that never set a SexLab submissive. Falls back to Hentairim's scene-position-0
;rule, gated on an empty submissive list.
Bool Function NecroTargetByPosition(Actor a)
	if !CurrentThread || CurrentThread.GetSubmissives().length > 0
		return false
	endif
	return CurrentThread.GetPositionIdx(a) == 0
EndFunction



int function  GetFullEnjoyment()
	int enjoyment = CurrentThread.GetEnjoyment(actorref) as int
	printdebug("Enjoyment : " + enjoyment)
	return enjoyment
endfunction

bool IsOrgasming

String Function GetHentaiExpression()

	string 	HentaiScenario = SLOVE_Utils.GetHentaiScenario()
	if !isplayer || HentaiScenario == ""
		bool giving = IsGivingAnalPenetration() || IsGivingVaginalPenetration() || IsGettingSuckedoff()
		int enj = 0
		if gender == 0
			enj = GetFullEnjoyment() ;one thread call, reused by both branches below
		endif
		if IsOrgasming
			HentaiScenario = "orgasm"
		elseif giving && !Isintense()
			HentaiScenario = "grunt"
		elseif giving && Isintense()
			HentaiScenario = "intensegrunt"
		elseif enj > 70 && !Isintense() && gender == 0
			HentaiScenario = "closetoorgasm"
		elseif enj > 70 && Isintense() && gender == 0
			HentaiScenario = "closetoorgasmintense"
		elseif (IsCowgirl() || IsGivingAnalPenetration() || IsGivingVaginalPenetration() ) && !IsVictim
			HentaiScenario = "attacking"
		elseif IsGettingStimulated()
			if Isintense()
				HentaiScenario = "grunt"
			else
				HentaiScenario = "Leadin"
			endif
		elseif IsEnding()
			if IsVictim
				HentaiScenario = "unamusedending"
			else
				HentaiScenario = "Panting"
			endif
		else
			if Isintense()
				HentaiScenario = "intensegrunt"
			else
				HentaiScenario = "grunt"
			endif
		Endif
	endif

	return HentaiScenario

EndFunction

function resetexpressions()

	;SLS owns the player's face during its ahegao and wants it to persist past the
	;scene end - don't wipe it. SLS clears its own face when its ahegao finishes.
	if SLSAhegaoActive
		return
	endif

	;a face another mod took with a mute event (SLOVE_Mute_* with numArg >= 1) is not
	;ours to reset: its owner may want it kept past the scene end (a death face), and
	;SexLab's own scene-end reset still clears a living actor. The latch decides
	;(see FaceHandedOver); the live read covers a mute that arrived since the last
	;tick. The MFEE morphs below are ours to revert either way.
	if !FaceHandedOver && SLOVE_Utils.MuteLevel(actorref, ThreadID) < 2
		;0.1 = near-instant: the default 0.75 makes the reset itself a slow smooth
		;transition that a concurrently-interpolating apply can win against
		MfgConsoleFuncExt.resetmfg(actorref, 0.1)
	endif
	if hasmfee || HasMFEEVanillaRace
		MuFacialExpressionExtended.RevertExpression(actorref)
		PaintedVanillaAhegao = false
	endif

endfunction


Bool HasMFEE = false
Bool HasMFEEVanillaRace = false
int  EnabledMFEETongue = 0
int EnabledMFEEAhegao = 0
bool MFEEAddTongue = false
bool MFEEAddAhegao = false
;SLO VE painted the vanilla-race MFEE ahegao (expression 0 / morph 0) itself. Kept so
;one another mod painted is never painted over, retracted or mistaken for ours (see
;FullExpressionPass, ForeignMFEETongue, RetractOwnAhegao). Per instance, no StorageUtil
;copy: MFEE saves no morph, so after a load the face is bare and ours is repainted, and
;marked again, while the face calls for it. An ahegao of ours that a lost teardown
;left painted looks foreign to the next scene, which then shows no tongue of ours; that
;scene's end-of-scene RevertExpression clears it
bool PaintedVanillaAhegao = false
int ahegaophonemebigaah
int tonguephonemebigaah
int tonguephonemeoh
int ahegaolookupmodifier
String EnableErinMFEE  = "SLOVE/ErinMFEEConfig.json"

Function CheckHasMFEE()
	;check if has MFEE (one native version probe + one race-name read, reused below)
	int mfeeVersion = MuFacialExpressionExtended.GetVersion()
	string raceName = actorref.GetRace().getname()
	if mfeeVersion > 0 && (raceName == "Erin" || raceName == "Elin")
		HasMFEE = true
		EnabledMFEETongue = JsonUtil.GetIntValue(EnableErinMFEE,"enablemfeetongue",0)
		EnabledMFEEAhegao = JsonUtil.GetIntValue(EnableErinMFEE,"enablemfeeahegao",0)
		ahegaophonemebigaah = JsonUtil.GetIntValue(EnableErinMFEE,"ahegaophonemebigaah",0)
		tonguephonemebigaah = JsonUtil.GetIntValue(EnableErinMFEE,"tonguephonemebigaah",0)
		tonguephonemeoh	 = JsonUtil.GetIntValue(EnableErinMFEE,"tonguephonemeoh",0)
		ahegaolookupmodifier = JsonUtil.GetIntValue(EnableErinMFEE,"ahegaolookupmodifier",0)
	elseif mfeeVersion > 0
		HasMFEEVanillaRace = true
	endif
endfunction


Float function GetSecondsSinceLastOrgasm()

	return CurrentThread.Gettimetotal() - LastOrgasmtime

endfunction

float function GetExpressionUpdateSeconds()
	if IsPlayer
		if Isintense()
			return pcintenseexpressionupdateinseconds
		else
			return pcnonintenseexpressionupdateinseconds
		endif
	else
		if Isintense()
			return npcintenseexpressionupdateinseconds
		else
			return npcnonintenseexpressionupdateinseconds
		endif
	endif

EndFunction

string NPCTongueFile  = "SLOVE/NPCTongue.json"
int enablenpctongue = 0

Function InitializeAddNPCTongue()
	printdebug("enablenpctongue : " + enablenpctongue)
	enablenpctongue = JsonUtil.GetIntValue(NPCTongueFile, "enablenpctongue", 0)

	FHUTongueTypeArmor =  GetTongueType()
	CacheFHUTongues()
	;PLAYER-ONLY pre-add of the ROLLED tongue. Giving the player their chosen tongue
	;at init (scene start) - not at equip time - lets its 3D initialize, so the
	;mid-scene EquipItem in AddTongue actually renders it on the player (a freshly
	;auto-added item does not reliably attach to the player's facegen). NPCs are
	;never pre-added - an inventory add redresses them, so they auto-add on equip.
	;The Director strips it back off at scene end (RemoveTongueItems). Gated on
	;enabletongue - GetTongueType always rolls a variant for the player, so without
	;this the player gets a (never-equipped) tongue armor added every scene even when
	;the feature is off (the show path at HentairimUpdateStageData is EnableTongue-gated).
	if enabletongue == 1 && IsPlayer && FHUTongueTypeArmor && actorref.GetItemCount(FHUTongueTypeArmor) == 0
		actorref.AddItem(FHUTongueTypeArmor, abSilent = true)
	endif
endfunction

armor FHUTongueTypeArmor
string FHUTongueNodeName = "" ;SAVE-COMPAT: retained (unused by new code) so a save made on the old node-toggle build keeps a matching script layout - removing a script variable mid-playthrough breaks save loading
bool FHUTongueShown = false   ;we equipped the rolled tongue and it is currently worn

Armor function GetTongueType()

	;Khajiit and Argonians have a model setting of their own (they wear copies fitted
	;to the muzzle, where another length may suit better): -1, or the key missing,
	;follows expressions.tonguetype; 0 rolls; 1-10 picks
	int beasttype = BeastTongueType()
	if beasttype >= 0
		FHUTongueType = beasttype
	endif
	if FHUTongueType == 0
		FHUTongueType = Utility.RandomInt(1, 10)
	endif
	string name = actorref.getdisplayname()
	int TongueType
	armor Tongue
	if isplayer
		TongueType = FHUTongueType
	elseif enablenpctongue == 1
		;named entry wins (-1 opts that NPC out); unlisted NPCs fall back to the
		;configured fhutonguetype. The old whitelist-only default (99) existed to
		;contain the equip-driven outfit redress - gone now that the armors are
		;pre-added in the presex window and mid-scene traffic is equip-only
		TongueType = JsonUtil.GetIntValue(NPCTongueFile, name, 0)
		if TongueType == 0
			TongueType = FHUTongueType
		endif
	endif

	;SLOVE tongue armors (bundled HALO HDT lingas) are sequential in SLOVE.esp:
	;SLOVE_Tongue1Armor..10Armor = 0x000813..0x00081C, so type N = 0x000812 + N
	if TongueType >= 1 && TongueType <= 10
		Tongue = Game.GetFormFromFile(0x000812 + TongueType, "SLOVE.esp") as Armor
	endif

	;An actor who already has one of our tongues keeps THAT one for the scene. This
	;function runs again when the effect re-initializes mid-scene (a stale-save reload
	;of the config, a re-adopted scene), and with tonguetype = 0 it then rolls another
	;model: the variant worn or carried from the first roll would no longer be the one
	;RemoveTongue knows, and the player would be handed a second armor. The tongues
	;are stripped at scene end, so a new scene always starts from a fresh choice.
	if Tongue
		Armor carried = CarriedTongue()
		if carried
			Tongue = carried
		endif
	endif

	FHUTongueTypeArmor = Tongue
	return Tongue
endfunction

;-1 = this actor's race has no tongue model setting of its own (or it is set to -1)
int Function BeastTongueType()
	Race actorrace = actorref.GetRace()
	if !actorrace
		return -1
	endif
	;the four races the fitted armor addons list (SLOVE_TongueAA{N}_Khajiit / _Argonian)
	int raceid = actorrace.GetFormID()
	if raceid == 0x00013745 || raceid == 0x00088845 ;KhajiitRace, KhajiitRaceVampire
		return SLOVE_Config.GetInt("expressions.tonguetypekhajiit", -1)
	elseif raceid == 0x00013740 || raceid == 0x0008883A ;ArgonianRace, ArgonianRaceVampire
		return SLOVE_Config.GetInt("expressions.tonguetypeargonian", -1)
	endif
	return -1
EndFunction

;the tongue variant this actor already has in inventory (worn or not), if any
Armor Function CarriedTongue()
	int ci = 0
	while ci < 10
		;SLOVE_Tongue{ci+1}Armor = 0x000813 + ci
		Form variant = Game.GetFormFromFile(0x000813 + ci, "SLOVE.esp")
		if variant && actorref.GetItemCount(variant) > 0
			return variant as Armor
		endif
		ci += 1
	endwhile
	return none
EndFunction

;all ten tongue variants and their shared biped slot mask, cached once so
;EquippedTongue can also spot a different variant than the one we rolled (another
;mod's tongues are other forms, Fill Her Up's on slot 55, and are not seen). Names keep
;the FHU* prefix for save-compat (renaming a script member breaks saves)
Form[] FHUAllTongues
int FHUTongueSlotMask = 0

Function CacheFHUTongues()
	FHUTongueSlotMask = 0
	FHUAllTongues = new Form[10]
	int i = 0
	while i < 10
		;SLOVE_Tongue{i+1}Armor = 0x000813 + i
		FHUAllTongues[i] = Game.GetFormFromFile(0x000813 + i, "SLOVE.esp")
		i += 1
	endwhile
	Armor firstTongue = FHUAllTongues[0] as Armor
	if firstTongue
		FHUTongueSlotMask = firstTongue.GetSlotMask()
	endif
EndFunction


;-------------------------------Hentairim Expressions Functions END---------------------------------

;-----------------------BASE HENTAIRIM Update Functions-----------------------------

Bool IsHugePP
;scene tags are constant per scene: queried once on scene/label change instead
;of 3 HasSceneTag externals per expression pass
bool SceneTagFaint = false
bool SceneTagDoggy = false
bool SceneTagLickScene = false ;scene classified as one where a licking tongue fits (lesbian/ff/cunnilingus/licking; NOT 69 - it can involve a penis) - GATES the live oral physics flag
bool SceneTagRimScene = false ;scene tagged as a rimjob (rimjob/rimming/anilingus) - enables the rim branch of the oral tongue (no physics signal exists for it)
string CurrentSceneID = ""
string currentStageID = ""
Int currentStage = -1
Int ThreadID = -1
bool IsVictim
float DirectorLastLabelTime
float DirectorLastPhysicsLabelTime

Function HentairimPrepare()
	printdebug("--------------------Hentairim Prepare Initial Data START-----------------")
	ThreadID = CurrentThread.GetThreadID()
	IsHugePP = IsHugePP()
	HentairimUpdateStageData()
	IsVictim = IsVictim(Actorref)

	printdebug("ThreadID : " + ThreadID)
	printdebug("Partner IsHugePP : " + IsHugePP)

	printdebug("--------------------Hentairim Prepare Initial Data END-----------------")
endfunction



Function HentairimUpdateStageData()
	printdebug("Updating Labels")

	printdebug("DirectorLastLabelTimeCheck: local=" + DirectorLastLabelTime + " master=" + MasterScript.GetDirectorLastLabelTime())
	bool stagechanged
	if OnPCThread()
		stagechanged = DirectorLastLabelTime != MasterScript.GetDirectorLastLabelTime() || DirectorLastPhysicsLabelTime != MasterScript.GetDirectorLastPhysicsLabelTime()
	else
		;NPC-only scene: the Director tracks only the PC's thread, so its label-time stamp
		;never moves for us. Gate on our OWN thread's scene/stage change instead.
		stagechanged = CurrentSceneID != CurrentThread.GetActiveScene() || currentStageID != CurrentThread.GetActiveStage()
	endif
	if stagechanged
		printdebug("Animation, Stage or Physics Labels Different. Updating Stage Data")
		TongueGateBlocked = false ;stale gate-deferred rolls don't survive a label change
		string prevSceneID = CurrentSceneID
		CurrentSceneID = CurrentThread.GetActiveScene()
		currentStageID = CurrentThread.GetActiveStage()
		currentstage = GetLegacyStageNum(CurrentSceneID, currentStageID)
		if CurrentSceneID != prevSceneID
			;new scene - refresh the per-scene tag cache
			SceneTagFaint = CurrentThread.HasSceneTag("faint") || CurrentThread.HasSceneTag("sleep") || CurrentThread.HasSceneTag("sleeping") || CurrentThread.HasSceneTag("necro") || CurrentThread.HasSceneTag("unconscious")
			SceneTagDoggy = CurrentThread.HasSceneTag("Doggy") || CurrentThread.HasSceneTag("Doggystyle") || CurrentThread.HasSceneTag("Doggy Style")
			;lowercase literals: the SLSB-converted registries store tags lowercased
			;(billyy,sex,lesbian,...) and HasSceneTag may compare exactly
			;NOTE: "69" is deliberately NOT here - a 69 can be M/F, where one partner IS
			;fellating a penis, so classifying the whole scene as no-penis "lick" would let
			;a tongue show during that blowjob half. Leave 69 to the per-actor oral label
			;(CUN vs SBJ/FBJ) instead. lesbian/ff are safe (two females = genuinely no penis).
			SceneTagLickScene = CurrentThread.HasSceneTag("lesbian") || CurrentThread.HasSceneTag("ff") || CurrentThread.HasSceneTag("cunnilingus") || CurrentThread.HasSceneTag("cun") || CurrentThread.HasSceneTag("licking") || CurrentThread.HasSceneTag("lick")
			SceneTagRimScene = CurrentThread.HasSceneTag("rimjob") || CurrentThread.HasSceneTag("rimming") || CurrentThread.HasSceneTag("anilingus")
			printdebug("SceneTagLickScene=" + SceneTagLickScene + " SceneTagRimScene=" + SceneTagRimScene + " for scene " + CurrentSceneID)
		endif

		UpdateLabels(actorref)

		printdebug("PC Thread Position : " + CurrentThread.GetPositionIdx(Actorref))
		printdebug("current Animation : " + CurrentSceneID)
		printdebug("current StageID : " + currentStageID)
		printdebug("current stage number: " + currentstage)


		int rand = Utility.RandomInt(1,100)
		float chancemultiplier = 1
		if IsBroken()
			chancemultiplier = chancemultiplier * 2
		EndIf

		;the three tongue justifications, shared by add and retract so the two
		;can never disagree: lick (tag gate + live P+ proximity flags), intense
		;receiving, and attacking positions. The chance rolls only gate the ADD
		bool oralTongue = IsOralTongueActive() && cunusetongue == 1
		bool intenseTongue = (IsIntense() || isbroken()) && IsGettingPenetrated()
		bool attackingTongue = (IsCowgirl() || IsGivingAnalPenetration() || IsGivingVaginalPenetration()) && !IsVictim

		;record when a tongue condition last held. The oral condition rides on live
		;physics distance (mouth-to-target proximity), which drops for a frame as the
		;head moves during animation and then snaps back - so don't retract the instant
		;it goes false; a retract must wait out tongueretractgraceseconds of NO condition.
		if oralTongue || intenseTongue || attackingTongue
			TongueConditionLastTrue = Utility.GetCurrentRealTime()
		endif

		;full tongue-decision dump: exactly why a tongue does/doesn't appear this
		;stage - the three conditions with their sub-parts, the roll vs thresholds,
		;and the current equipped/shown state. Gated so the string (several external
		;calls) is only built when debugging - printdebug args evaluate even when off
		if enableprintdebug == 1
			printdebug("TONGUE-EVAL actor=" + actorref.GetDisplayName() + " scene=" + CurrentSceneID + " stage=" + currentstage + " equipped=" + EquippedTongue() + " shown=" + FHUTongueShown + " EnableTongue=" + EnableTongue + " cunuse=" + cunusetongue + " || oral=" + oralTongue + " [CUN=" + IsCunnilingus() + " lickTag=" + SceneTagLickScene + " oralActive=" + IsOralTongueActive() + "] intense=" + intenseTongue + " [isIntense=" + IsIntense() + " broken=" + IsBroken() + " penetrated=" + IsGettingPenetrated() + "] attacking=" + attackingTongue + " || rand=" + rand + " needIntense<=" + (chancetostickouttongueduringintense * chancemultiplier) + " needAttack<=" + (chancetostickouttongueduringattacking * chancemultiplier))
		endif

		if EquippedTongue()
			;deterministic retract: unequip as soon as NO tongue condition holds
			;anymore (the stage/labels moved on) - no keep/strip roll, a tongue
			;that randomly outlives its trigger reads as weird
			if !(oralTongue || intenseTongue || attackingTongue) && (Utility.GetCurrentRealTime() - TongueConditionLastTrue) >= tongueretractgraceseconds
				printdebug("Retracting tongue - no condition held for the grace window (" + tongueretractgraceseconds + "s)")
				RemoveTongue()
			EndIf
		else
			;this branch is the else of "if EquippedTongue()", so no re-check needed
			if EnableTongue == 1
				if oralTongue || (intenseTongue && rand <= chancetostickouttongueduringintense * chancemultiplier) || (attackingTongue && rand <= chancetostickouttongueduringattacking * chancemultiplier)
					printdebug("Adding Tongue")
					AddTongue()
				endif
			EndIf
		endif

		;remove mask if giving BJ
		if IsSuckingoffOther()
			unequipmask(actorref)
		endif
		DirectorLastLabelTime = MasterScript.GetDirectorLastLabelTime()
		DirectorLastPhysicsLabelTime = MasterScript.GetDirectorLastPhysicsLabelTime()
	endif

endfunction

String Stimulationlabel
String PenisActionLabel
string OralLabel
string EndingLabel
string PenetrationLabel
string Labelsconcat
;sexLabThreadController.ActorAlias(actorInQuestion).GetFullEnjoyment()

;true when this effect's actor is in the PLAYER's tracked scene - keep the Director's
;rich physics-overlaid labels. False for an NPC-only scene, where the Director tracks
;a different (or no) thread, so we self-compute base labels off our own thread.
bool Function OnPCThread()
	return CurrentThread && CurrentThread.HasPlayer()
endfunction

;The scene-gone test FullExpressionPass has always made, shared with the yield
;branch in OnUpdate: the actor is in no scene any more, or - for a PC-scene actor
;only - the Director is tearing the PC scene down (a PC scene ending must not end
;an NPC-scene effect, which goes with its own thread).
bool Function SceneGone()
	return !Sexlab.GetThreadByActor(actorref) || (OnPCThread() && MasterScript.AnimationisEnding())
endfunction

Function UpdateLabels(actor char)
	printdebug("--------------------Hentairim Updating Labels START-----------------")

	if OnPCThread()
		;PC scene: rich Director labels (physics overlay + climax annotations) - unchanged
		Stimulationlabel = MasterScript.GetStimulationlabel(char)
		PenisActionLabel  = MasterScript.GetPenisActionLabel(char)
		OralLabel  = MasterScript.GetOralLabel(char)
		EndingLabel  = MasterScript.GetEndingLabel(char)
		PenetrationLabel = MasterScript.GetPenetrationLabel(char)
	else
		;NPC-only scene: self-compute BASE tag labels from our own thread (no physics
		;overlay - coarse but correct; the Director's arrays don't cover our thread)
		ComputeOwnThreadLabels(char)
	endif

	Labelsconcat = "1" +Stimulationlabel + "1" + PenisActionLabel + "1" + OralLabel + "1" + PenetrationLabel + "1" + EndingLabel
	PrintDebug("Stimulationlabel :" + Stimulationlabel + ", PenisActionLabel :" +  PenisActionLabel  + ", OralLabel :" +  OralLabel  + ", PenetrationLabel :" +  PenetrationLabel  + ", EndingLabel :" +  EndingLabel)

	printdebug("--------------------Hentairim Updating Labels END-----------------")
endfunction

;Base tag labels for an NPC-only scene, computed from our OWN thread (the Director's
;label arrays only cover the player's thread). Uses the same stateless tag helpers the
;Director calls in UpdateLabelsArr - just no physics overlay / climax annotation (coarse
;is fine for ambient NPC scenes). A missing/short array leaves the label "".
Function ComputeOwnThreadLabels(actor char)
	Stimulationlabel = ""
	PenisActionLabel = ""
	OralLabel = ""
	EndingLabel = ""
	PenetrationLabel = ""
	if !CurrentThread
		return
	endif
	int idx = CurrentThread.GetPositionIdx(char)
	if idx < 0
		return
	endif
	string sceneid = CurrentThread.GetActiveScene()
	int stagenum = GetLegacyStageNum(sceneid, CurrentThread.GetActiveStage())
	actor[] al = CurrentThread.GetPositions()
	;one tag read and one classify for this position's five labels (since 0.7.10)
	string[] lbl = SLOVE_Hentairim_Tags.GetPositionLabels(sceneid, stagenum, idx)
	Stimulationlabel = lbl[0]
	PenisActionLabel = lbl[1]
	OralLabel = lbl[2]
	PenetrationLabel = lbl[3]
	EndingLabel = lbl[4]
EndFunction
;-----------------------BASE HENTAIRIM Update Functions END-----------------------------


;-----------------------Hentairim Common Utilities START--------------------------------------

Bool Function Isintense()
	return stringutil.find(Labelsconcat ,"1F") > -1 || stringutil.find(Labelsconcat ,"BST") > -1
endfunction

Bool Function IsGettingStimulated()
	return Stimulationlabel == "SST" ||  Stimulationlabel == "FST"
endfunction

Bool Function IsSuckingoffOther()
	return OralLabel == "SBJ" ||  OralLabel == "FBJ"
endfunction

;True only when the actor's mouth is actually occupied by a penis - i.e. a real
;blowjob, which blocks the licking tongue. SBJ/FBJ are the only oral "blowjob"
;labels, but SexLab tags F/F cunnilingus with them too (there is no cunnilingus-
;specific oral label in this pipeline; the CUN label rides the intermittent P+
;NiType detector). Distinguish PER-ACTOR by the oral partner's sex: a male crotch is
;a penis in the mouth (block the tongue), a female crotch is cunnilingus (tongue OK).
;This replaces the old !SceneTagLickScene heuristic, which misfired on an MF scene
;tagged BOTH "cunnilingus" and "blowjob" (the scene tag can't tell the two acts apart).
;Falls back to that heuristic only when the partner can't be resolved. Gates the tongue
;add/remove only - IsSuckingoffOther still drives the breathing/mask logic unchanged.
Bool Function MouthOccupiedByPenis()
	if !IsSuckingoffOther()
		return false
	endif
	Actor rcv = OralReceiver()
	if rcv
		return MasterScript.HasPenis(rcv) ;penis crotch = penis in mouth
	endif
	return !SceneTagLickScene
endfunction

;True while Accurate Penetration drives this actor's jaw. PPA ships a mouth preset of its
;own ([[FacialPreset]] with Targets = ["Mouth"]): it opens the mouth just before the tip
;reaches the lips, every frame, only while it measures a partner there. Our blowjob preset
;is one fixed shape held for the whole SBJ/FBJ stage, and the two wrote the same channels
;with different shapes. Keyed on PPA's reading (a partner at the mouth in this pass's
;sites mask), not on the oral label, so a label that lags or misnames the stage yields
;too. The hold keeps the yield through the frames between strokes. Off with
;expressions.ppadrivesmouth = 0 (a user who removed PPA's mouth preset) or PPA's
;[General] EnableExpressionSystem = false: then our preset drives the jaw as before.
Bool Function PPAOwnsMouth()
	if !YieldMouthToPPA
		return false
	endif
	float now = Utility.GetCurrentRealTime()
	if Math.LogicalAnd(PassPPASites, 2) != 0 ;1 << 1, PPA's Mouth site
		PPAMouthSeenAt = now
		return true
	endif
	;real time restarts with the game: a stamp from another session reads as negative
	float since = now - PPAMouthSeenAt
	return PPAMouthSeenAt > 0.0 && since >= 0.0 && since < PPAMouthHoldSeconds
EndFunction


Bool Function IsgettingPenetrated()
	return IsGettingAnallyPenetrated() || IsGettingVaginallyPenetrated()
endfunction

;Which orifice is penetrated is decided by the authored animation LABELS - they
;are the reliable authority and never disagree with themselves mid-thrust. The
;PPA bridge does NOT override them here (it used to, which lost anal
;detection whenever PPA classified a DP as a single act, and flickered off on a
;momentary depth dip). Live measurement is applied separately, only where it is
;actually wanted, via MeasuredPenetrationActive() at the huge-partner ahegao gate.
Bool Function IsGettingVaginallyPenetrated()
	return PenetrationLabel == "SVP" || PenetrationLabel == "FVP" || PenetrationLabel == "SCG" || PenetrationLabel == "FCG" || PenetrationLabel == "SDP" || PenetrationLabel == "FDP"
endfunction

Bool Function IsGettingAnallyPenetrated()
	return PenetrationLabel == "SAP" || PenetrationLabel == "FAP"  || PenetrationLabel == "SAC" || PenetrationLabel == "FAC" || PenetrationLabel == "SDP" || PenetrationLabel == "FDP"
endfunction

;True when the PPA bridge confirms penetration is physically happening on this
;actor right now, OR when the bridge is not tracking this actor at all (nothing
;to gate on, so don't suppress). Checks only the live DEPTH, not PPA's orifice
;classification: the label already established the orifice, so a DP that PPA tags
;as one act still counts. Depth is the "deepest active interaction" value - 0.0
;only when genuinely idle - so this won't strobe between thrusts.
Bool Function MeasuredPenetrationActive()
	if PassPPACtx <= 0
		return true
	endif
	return PassPPADepth > 0.0
endfunction

Bool Function IsKissing()
	return OralLabel == "KIS"
endfunction

Bool Function IsCunnilingus()
	return OralLabel == "CUN"
endfunction

Bool Function IsGivingAnalPenetration()
	return PenisActionLabel == "FDA" || PenisActionLabel == "SDA"
endfunction

Bool Function IsGivingVaginalPenetration()
	return PenisActionLabel =="FDV" || PenisActionLabel == "SDV"
endfunction


Bool Function IsGettingSuckedoff()
	return PenisActionLabel == "SMF" ||  PenisActionLabel == "FMF"
endfunction

Bool Function IsCowgirl()
	return PenetrationLabel == "SCG" ||  PenetrationLabel == "FCG" ||  PenetrationLabel == "SAC" ||  PenetrationLabel == "FAC"
endfunction

Bool Function IsEnding()
	return EndingLabel == "ENI" || EndingLabel == "ENO"
endfunction


Bool function IshugePP()
	if position != 0
		return false
	endif
	return masterscript.ishugepp(actorref)
EndFunction


int Function GetLegacyStageNum(String asScene, String asStage)
	string[] all_stages = SexlabRegistry.GetAllStages(asScene)
	if SexlabRegistry.StageExists(asScene, asStage)
		int stage_num = all_stages.find(asStage)+1
		return stage_num
	endif
	return 0
EndFunction




Bool Function IsVictim(actor char)
	return CurrentThread.GetSubmissive(char)
endFunction

Bool Function IsBroken()
	;resistance system: broken state is written to StorageUtil by SLOVE_Resistance
	;and read back through the Director (firewall-clean)
	return MasterScript.IsBroken(actorref)
endfunction


Function PrintDebug(string Contents = "")
	if enableprintdebug == 1
		SLOVE_Log.WriteLog(actorref.getdisplayname() + " HentaiRim Expressions " + Contents, 0)
	endif
endfunction


