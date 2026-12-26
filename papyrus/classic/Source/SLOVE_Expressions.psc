Scriptname SLOVE_Expressions extends ActiveMagicEffect
{Per-actor facial expressions for SLO VE scenes. Ported from
 HentairimExpressions; driven by SLOVE_Director labels and JSON face presets.}

SLOVE_Director Property MasterScript Auto
SexLabFramework Property SexLab Auto
sslThreadController CurrentThread = None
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

	;the actor's LIVE scene: in back-to-back scenes GetActorController still answers
	;with the finished thread for about 10s (see SLOVE_Director.LiveThread)
	CurrentThread = MasterScript.LiveThread(Actorref)
	if CurrentThread == none
		;the spell landed as the scene was already dying (or on the wrong actor) -
		;bail cleanly instead of limping on with a half-initialized instance
		PrintDebug("no SexLab thread for this actor - removing expressions spell")
		SceneEnded = true
		RemoveExpressions()
		return
	endif
	;establish positions
	position = currentthread.Positions.Find(actorref)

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
		position = currentthread.Positions.Find(actorref)
	endif
EndEvent

float LastOrgasmtime

Event ExpressionsOrgasm(Form akactor, Int thread)
	If akactor != actorRef
		Return
	EndIf
	IsOrgasming = true
	LastOrgasmtime =  currentthread.TotalTime

EndEvent

;-----------------------Breathing micro-pass + preset cache state-----------------------
int TicksUntilFull = 0
int UpdateDeferCount = 0 ;bounded retries while the director is mid-update; force-proceed past the cap so a stuck flag can't freeze the face
int BreathBase0 = 0
bool BreathingAllowed = false
int enablebreathing = 1
float breathingupdateinseconds = 0.55
float tonguemouthopenthreshold = 0.4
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
	;controller going away.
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

	if IsSuckingoffOther() && removetongueonblowjob == 1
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
	;expressions.ahegaoitems. CLASSIC: AddTongue is gated off, so nothing of ours is
	;ever out and this never fires; kept in step with the P+ copy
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
	bool ahegaomouth = enableahegao == 1 && brokenface && HasMFEEVanillaRace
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
		;PaintedVanillaAhegao marks the ahegao as ours. One another mod painted (either
		;mood ahegao) is neither painted over nor retracted here (the old retract zeroed
		;it every pass, fighting that mod). Ours found below 100 (a load: MFEE saves no
		;morph; facefix) is painted again while the face calls for it
		if ahegaomouth
			int ahegaoval = MuFacialExpressionExtended.GetExpressionValueByNumber(actorref,0,0)
			if ahegaoval != 100 && (PaintedVanillaAhegao || (ahegaoval == 0 && MuFacialExpressionExtended.GetExpressionValueByNumber(actorref,0,1) == 0))
				MuFacialExpressionExtended.SetExpressionByNumber(actorref,0,0,100) ;ahegao 1
				PaintedVanillaAhegao = true
			endif
		elseif PaintedVanillaAhegao
			;the broken face ended mid-scene - retract the painted ahegao (it
			;otherwise persists until scene-end RevertExpression)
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
	;Floor the tongue hold (the tongueoutphonemeoverride preset's non-zero channels, see
	;BuildTongueHold - the jaw openers GetMeasuredMouthOpen keys on, so this also keeps the
	;jaw gate from retracting the tongue) whenever a tongue is out and lipsync isn't actively
	;driving the mouth. No-op when the tongue-out branch already set it, and (classic) inert
	;while tongues stay gated off. The preset's zero channels (e.g. MFEE's 'oh') are left
	;untouched.
	bool tongueHold = (EquippedTongue() || MFEEAddTongue) && !(AudioUtil.IsLipSyncActive(actorref) && !LipSyncBlockedForFace)
	if tongueHold
		if TongueHoldCount == 0 ;instance resumed from a save made before the hold list existed
			BuildTongueHold()
		endif
		int holdIdx = 0
		while holdIdx < TongueHoldCount
			float holdVal = TongueHoldVals[holdIdx] / 100.0
			if result[TongueHoldIds[holdIdx]] < holdVal
				result[TongueHoldIds[holdIdx]] = holdVal
			endif
			holdIdx += 1
		endwhile
	endif

	;PPA has the mouth: apply the face without its 16 phonemes (Mfg Fix NG's open-mouth
	;flag skips them), so PPA's own mouth preset drives the jaw from its measurement while
	;eyes, brows and mood stay ours. A tongue hold keeps the phonemes: the tongue needs
	;the jaw held open whatever PPA does with it.
	bool skipPhonemes = ppaMouth && !tongueHold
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

Function AddTongue()
	;CLASSIC: the contact tongue (shown during cunnilingus/blowjob) is P+-only - classic
	;has no oral-contact detection to time it, so it stays off. This no-ops BOTH backends
	;(the MFEE morph tongue and the FHU armor tongue) and the mid-scene fallback AddItem,
	;so NPCs never receive a tongue armor here either (no redress). Ahegao is unaffected:
	;MFEEAddAhegao is set from the broken/orgasm path and carries its own tongue-out, and
	;it already blocks this function anyway. (Body-only gate; function kept for save-compat.)
	return

	;one mask scan per call: WearingMask walks worn slots with externals, and a
	;printdebug ARGUMENT is evaluated even when debug is off - the old code built
	;the debug string (scanning once) and then scanned again in the gate below
	Armor wornMask = WearingMask(actorref)
	if enableprintdebug == 1
		printdebug("AddTongue: Starting. MFEEAddAhegao=" + MFEEAddAhegao + " WearingMask=" + (wornMask != none) + " IsSuckingoffOther=" + IsSuckingoffOther() + " EnableTongue=" + EnableTongue + " HasDeviousGag=" + HasDeviousGag(actorref) + " IsUnconcious=" + IsUnconcious() + " EquippedTongue=" + EquippedTongue())
	endif

	if MFEEAddAhegao || wornMask != none || IsSuckingoffOther() || EnableTongue != 1 || HasDeviousGag(actorref) || IsUnconcious() || EquippedTongue()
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
			;show = plain EquipItem. The armor is already in the inventory:
			;the Director pre-adds every variant in the AnimationStarting
			;presex window (before SexLab strips), and equipment traffic on
			;an already-carried item does not wake the NPC outfit AI - only
			;inventory ADDs do. The AddItem below is a fallback for scenes
			;adopted without the presex hook (mid-scene reload, missed event)
			if actorref.GetItemCount(FHUTongueTypeArmor) == 0
				actorref.AddItem(FHUTongueTypeArmor, abSilent = true)
			endif
			;the tongues are flagged NonPlayable - plain EquipItem is a
			;silent no-op on the PLAYER for non-playable items; EquipItemEx
			;bypasses the playable filter and is used for everyone (uniform
			;path, preventUnequip on, no equip sound)
			actorref.EquipItemEx(FHUTongueTypeArmor, 0, true, false)
			FHUTongueShown = true
		else
			printdebug("AddTongue: FHUTongueTypeArmor not defined (tongue disabled or not rolled), skipping equip.")
		endif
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
		if FHUTongueShown
			;hide = plain UnequipItem: equipment traffic on a carried item does
			;not wake the NPC outfit AI (only inventory ADDs do, and those all
			;happen in the presex window). CleanupTongueItem stays as the
			;scene-end backstop
			if FHUTongueTypeArmor && actorref.IsEquipped(FHUTongueTypeArmor)
				actorref.UnequipItemEx(FHUTongueTypeArmor, 0, false) ;Ex mirrors the NonPlayable-safe equip, uniform for everyone
			endif
			FHUTongueShown = false
		endif
	endif
endfunction

;scene-end teardown for the FHU tongue: unequip our worn variant only. The
;item REMOVAL is the Director's job (RemoveTongueItems in DirectorEndScene) -
;the tongues must not persist between scenes, and at scene end the inventory
;traffic is harmless (the actors are redressing anyway)
Function CleanupTongueItem()
	FHUTongueShown = false
	if FHUTongueTypeArmor && actorref.IsEquipped(FHUTongueTypeArmor)
		actorref.UnequipItemEx(FHUTongueTypeArmor, 0, false) ;Ex mirrors the NonPlayable-safe equip, uniform for everyone
	endif
	;NPC-ONLY scenes never reach the Director's RemoveTongueItems sweep
	;(DirectorEndScene is the player-scene path), so the tongue auto-added on
	;equip stayed in the NPC's inventory forever. Classic tongues are NonPlayable
	;(the outfit AI won't self-equip them, unlike the P+ build), but the leaked
	;item still accumulates per NPC - strip every variant here for non-player
	;actors; the player's pre-add stays the Director's job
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
		if CurrentThread
			sslActorAlias slAlias = CurrentThread.ActorAlias(actorref)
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
	;NecroTargetByPosition is the fallback for necro scenes that flag no victim at all
	;(the FunnyBizness necro pack does this) - it reinstates Hentairim's position-0 rule,
	;but only when nothing is flagged, so the aggressor-at-position-0 case is unaffected.
	return SceneTagFaint && (IsVictim || NecroTargetByPosition(actorref))
endfunction

;See SLOVE_Voice.NecroTargetByPosition: victim-flag-independent target ID for necro/faint
;scenes that never set a SexLab victim. Falls back to Hentairim's scene-position-0 rule,
;gated on an empty victim list.
Bool Function NecroTargetByPosition(Actor a)
	if !CurrentThread || CurrentThread.Victims.length > 0
		return false
	endif
	return CurrentThread.Positions.Find(a) == 0
EndFunction

;See SLOVE_Voice.SceneHasTag: on classic SexLab the thread's Tags array is start-context
;only (never filled from the chosen animation), so read the active sslBaseAnimation's own
;tag list - what the SLAL json registers and SLATE edits - with the thread check as bonus.
Bool Function SceneHasTag(String asTag)
	if !CurrentThread
		return false
	endif
	sslBaseAnimation anim = CurrentThread.Animation
	return (anim && anim.HasTag(asTag)) || CurrentThread.HasTag(asTag)
EndFunction



Int SLSOReadyCache = 0 ;0 = unknown, 1 = SLSO present, -1 = absent (lazy, cached once)

int function  GetFullEnjoyment()
	;SLSO's minigame pins SexLab's GetEnjoyment() at 0 all scene and keeps the live meter
	;in the alias's GetFullEnjoyment() (the value SLSO's own voice reads). Prefer that when
	;SLSO is present; fall back to GetEnjoyment() when SLSO is absent or the meter is 0.
	int enjoyment = -1
	if SLSOReadyCache == 0
		if SLOVE_Utils.isDependencyReady("SLSO.esp")
			SLSOReadyCache = 1
		else
			SLSOReadyCache = -1
		endif
	endif
	if SLSOReadyCache == 1
		sslActorAlias al = CurrentThread.ActorAlias(actorref)
		if al
			enjoyment = al.GetFullEnjoyment()
		endif
	endif
	if enjoyment <= 0
		enjoyment = CurrentThread.GetEnjoyment(actorref) as int
	endif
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

	return currentthread.TotalTime - LastOrgasmtime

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
string CurrentSceneID = ""
string currentStageID = ""
Int currentStage = -1
Int ThreadID = -1
bool IsVictim
float DirectorLastLabelTime
float DirectorLastPhysicsLabelTime

Function HentairimPrepare()
	printdebug("--------------------Hentairim Prepare Initial Data START-----------------")
	ThreadID = currentthread.tid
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
		;never moves for us. Gate on our OWN thread's animation/stage change instead.
		stagechanged = CurrentSceneID != (CurrentThread.Animation as string) || currentstage != CurrentThread.Stage
	endif
	if stagechanged
		printdebug("Animation, Stage or Physics Labels Different. Updating Stage Data")
		TongueGateBlocked = false ;stale gate-deferred rolls don't survive a label change
		string prevSceneID = CurrentSceneID
		CurrentSceneID = CurrentThread.Animation as string
		currentStageID = CurrentThread.Stage as string
		currentstage = CurrentThread.Stage
		if CurrentSceneID != prevSceneID
			;new scene - refresh the per-scene tag cache
			SceneTagFaint = SceneHasTag("faint") || SceneHasTag("sleep") || SceneHasTag("sleeping") || SceneHasTag("necro") || SceneHasTag("unconscious")
			SceneTagDoggy = SceneHasTag("Doggy") || SceneHasTag("Doggystyle") || SceneHasTag("Doggy Style")
		endif

		UpdateLabels(actorref)

		printdebug("PC Thread Position : " + currentthread.Positions.Find(Actorref))
		printdebug("current Animation : " + CurrentSceneID)
		printdebug("current StageID : " + currentStageID)
		printdebug("current stage number: " + currentstage)


		int rand = Utility.RandomInt(1,100)
		float chancemultiplier = 1
		if IsBroken()
			chancemultiplier = chancemultiplier * 2
		EndIf

		;the three tongue justifications, shared by add and retract so the two
		;can never disagree: cunnilingus (labels), intense receiving, and
		;attacking positions. The chance rolls only gate the ADD
		bool oralTongue = IsCunnilingus() && cunusetongue == 1
		bool intenseTongue = (IsIntense() || isbroken()) && IsGettingPenetrated()
		bool attackingTongue = (IsCowgirl() || IsGivingAnalPenetration() || IsGivingVaginalPenetration()) && !IsVictim

		;full tongue-decision dump: exactly why a tongue does/doesn't appear this
		;stage - the three conditions with their sub-parts, the roll vs thresholds,
		;and the current equipped/shown state. Gated so the string (several external
		;calls) is only built when debugging - printdebug args evaluate even when off
		if enableprintdebug == 1
			printdebug("TONGUE-EVAL actor=" + actorref.GetDisplayName() + " scene=" + CurrentSceneID + " stage=" + currentstage + " equipped=" + EquippedTongue() + " shown=" + FHUTongueShown + " EnableTongue=" + EnableTongue + " cunuse=" + cunusetongue + " || oral=" + oralTongue + " [CUN=" + IsCunnilingus() + "] intense=" + intenseTongue + " [isIntense=" + IsIntense() + " broken=" + IsBroken() + " penetrated=" + IsGettingPenetrated() + "] attacking=" + attackingTongue + " || rand=" + rand + " needIntense<=" + (chancetostickouttongueduringintense * chancemultiplier) + " needAttack<=" + (chancetostickouttongueduringattacking * chancemultiplier))
		endif

		if EquippedTongue()
			;deterministic retract: unequip as soon as NO tongue condition holds
			;anymore (the stage/labels moved on) - no keep/strip roll, a tongue
			;that randomly outlives its trigger reads as weird
			if !(oralTongue || intenseTongue || attackingTongue)
				printdebug("Retracting tongue - no condition holds (oral/intense/attacking all false)")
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
;labels. False for an NPC-only scene, where the Director tracks a different (or no)
;thread, so we self-compute labels off our own thread.
bool Function OnPCThread()
	return CurrentThread && CurrentThread.Positions.Find(playerref) >= 0
endfunction

;The scene-gone test FullExpressionPass has always made, shared with the yield
;branch in OnUpdate: the actor is in no scene any more, or - for a PC-scene actor
;only - the Director is tearing the PC scene down (a PC scene ending must not end
;an NPC-scene effect, which goes with its own thread).
bool Function SceneGone()
	return !Sexlab.GetActorController(actorref) || (OnPCThread() && MasterScript.AnimationisEnding())
endfunction

Function UpdateLabels(actor char)
	printdebug("--------------------Hentairim Updating Labels START-----------------")

	if OnPCThread()
		Stimulationlabel = MasterScript.GetStimulationlabel(char)
		PenisActionLabel  = MasterScript.GetPenisActionLabel(char)
		OralLabel  = MasterScript.GetOralLabel(char)
		EndingLabel  = MasterScript.GetEndingLabel(char)
		PenetrationLabel = MasterScript.GetPenetrationLabel(char)
	else
		ComputeOwnThreadLabels(char)
	endif

	Labelsconcat = "1" +Stimulationlabel + "1" + PenisActionLabel + "1" + OralLabel + "1" + PenetrationLabel + "1" + EndingLabel
	PrintDebug("Stimulationlabel :" + Stimulationlabel + ", PenisActionLabel :" +  PenisActionLabel  + ", OralLabel :" +  OralLabel  + ", PenetrationLabel :" +  PenetrationLabel  + ", EndingLabel :" +  EndingLabel)

	printdebug("--------------------Hentairim Updating Labels END-----------------")
endfunction

;Base tag labels for an NPC-only scene from our OWN thread (the Director's label arrays
;only cover the player's thread). Classic keys tags off the sslBaseAnimation + stage int.
Function ComputeOwnThreadLabels(actor char)
	Stimulationlabel = ""
	PenisActionLabel = ""
	OralLabel = ""
	EndingLabel = ""
	PenetrationLabel = ""
	if !CurrentThread
		return
	endif
	actor[] al = CurrentThread.Positions
	int idx = al.Find(char)
	if idx < 0
		return
	endif
	sslBaseAnimation anim = CurrentThread.Animation
	int stagenum = CurrentThread.Stage
	;one tag read and one classify for this position's five labels (since 0.7.10)
	string[] lbl = SLOVE_Hentairim_Tags.GetPositionLabels(anim, stagenum, idx)
	Stimulationlabel = lbl[0]
	PenisActionLabel = lbl[1]
	OralLabel = lbl[2]
	PenetrationLabel = lbl[3]
	EndingLabel = lbl[4]
endfunction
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


;classic: stages are plain integers - the "legacy stage num" IS the stage.
;asScene is unused (classic has no string scene id); kept for signature parity.
int Function GetLegacyStageNum(String asScene, String asStage)
	return asStage as int
EndFunction




Bool Function IsVictim(actor char)
	return currentthread.IsVictim(char)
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


