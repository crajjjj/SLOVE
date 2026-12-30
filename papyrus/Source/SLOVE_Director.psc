Scriptname SLOVE_Director extends ReferenceAlias
{SLO VE scene director. Slim port of Hentairim's IVDTControllerScript: the ONLY
 script in SLO VE allowed to touch SexLabFramework / SexLabThread / SexlabRegistry
 or raw SLPP mod events. Tracks the player scene, owns the label state (tags +
 physics overlay), applies the voice/expressions module spells, and re-broadcasts
 SLOVE-owned mod events for consumers. Attached to the PlayerAlias of
 SLOVE_MainQuest in SLOVE.esp.}

SexLabFramework Property SexLab Auto ;CK-filled - the only CK property on this script

actor playerref
Bool PlayerInScene = false
string currentSceneID
string currentStageID
Actor[] actorList
bool PCisAggressor
Bool AllFemale
bool PCisReceiving
bool PCisVictim
int PCposition
;labels and interaction times
float LastLabelUpdateTime
Float LastPhysicsLabelTime ;mid-stage physics label changes; separate from the stage-change latch above
;the label stamp's value between player scenes, lowered by one at every scene end and
;at every load with no player scene: the stamp then always moves at a scene end, even
;when it held 0 all scene, and never equals a value a loop still holds
float IdleLabelStamp
Bool UpdateNow = false
float updaterate = 0.5
;Modules Spells (SLO VE: runtime-resolved from SLOVE.esp, not CK-filled)
Spell ExpressionsSpell
Spell VoiceSpell
Spell SFXSpell
Spell ResistanceSpell
; resistance system enables (SLOVE.toml [resistance]); state itself lives in
; StorageUtil, written by SLOVE_Resistance and read via GetResistance/IsBroken
int enableresistance
int resenablepc
int resenablemalenpc
int resenablefemalenpc
int resenablecreaturenpc
;others
Faction schlongfaction
keyword TNG_Gentlewoman
keyword zad_DeviousGag
SexLabThread CurrentThread
int CurrentThreadid
int CurrentStageNum
Bool isAlmostFinalStage
Bool IsFinalStage
Bool IsEnding
Bool PCInSex

;SLO VE: cached SLOVE.toml [director] settings (re-read on load and per scene start)
int enablevoice
int suppresssexlabvoice
int enablesfx
int enableExpressions
int enablepcexpression
int enablefemalenpcexpression
int enablemalenpcexpression
int usephysicslabels
float physicsfastvelocity
float physicsslowfactor
int enableprintdebug
Bool WarnedConfigMissing = false

;SLO VE: NPC-only scene support ([director] enablenpcscenes/npcscenedistance/maxnpcscenes).
;Scenes the player is NOT in are adopted too when near the player and under the cap,
;getting ambient voice + expressions + SFX + resistance (NOT the PC dirty-talk engine,
;milk, or on-screen notifications). Each adopted NPC scene is driven by an
;SLOVE_NpcScene ability on one anchor actor; the per-actor module spells self-terminate
;with their own thread. NpcSceneAnchors holds the live anchors for the concurrency cap
;(pruned lazily - no decrement handshake to survive save/load).
int enablenpcscenes
float npcscenedistance
int maxnpcscenes
Spell NpcSceneSpell
Actor[] NpcSceneAnchors

;SLO VE: cached SLOVE.toml [milk] settings (Oninus Lactis NG + optional MME).
;Ported from Hentairim IVDTControllerScript (OninusLactislactate family); the
;boob-sensitivity/adventure hooks were dropped - SLO VE has no such systems.
int milkenable
int milkchanceonorgasm
int milkchanceintense
int milkchancenonintense
int milkrollinterval
int milkmintime
int milkmaxtime
int milklevelintense
int milklevelnonintense
int milkrequirebarechest
int milkmmeminfullness
Quest LactisQuest ;OninusLactis.esp 0xD61; cast to OninusLactis at call time
EffectShader UbeMilkLeak ;retired in 0.7.13 (see MilkLeakForUBE): always none, kept for save compatibility
bool HasInteractions ;SexLab P+ 2.19+ interaction API is there (SLOVE_Utils.HasInteractionAPI); probed again every scene and every game load
float NextMilkRollTime ;scene time of the next periodic penetration roll

;Called first time ever the mod is loaded
Event OnInit()

	Maintenance()

EndEvent

;Called on subsequent reloads of the save
Event OnPlayerLoadGame()

	Maintenance()
	ReconcileSceneOnLoad()
EndEvent

;RegisterForSingleUpdate does NOT survive save/load, so a save made mid-scene
;reloads with the update loop dead: OnUpdate never re-fires, labels freeze,
;SLOVE_SceneEnd never sends, and the stale PlayerInScene flag then makes
;DirectorSceneStart ignore every future scene. Reconcile the tracked scene
;against reality here.
Function ReconcileSceneOnLoad()
	if !PlayerInScene
		;SFX loops from a save older than 0.7.16 can still be spinning in NPC scenes long
		;over (GitHub issue 5). They run the code they were saved with, which ends only
		;when this stamp moves; between player scenes nothing else acts on it
		IdleLabelStamp -= 1.0
		LastLabelUpdateTime = IdleLabelStamp
		SLOVE_Strip.RestoreAll() ;procedural stripping left over from a scene whose end the save never saw
		return ;wasn't tracking a scene when the save was made - nothing was dropped
	endif
	;SexLab restores its threads slightly after the load event fires; give it a
	;short window before concluding the scene is really gone
	int tries = 0
	while !Sexlab.GetThreadByActor(PlayerRef) && tries < 10
		Utility.Wait(0.3)
		tries = tries + 1
	endwhile
	if Sexlab.GetThreadByActor(PlayerRef)
		printdebug("Reload mid-scene: re-adopting the running player scene")
		AdoptScene() ;re-applies spells (restarting per-actor loops) and restarts OnUpdate
	else
		printdebug("Reload after scene end: clearing stale scene state and orphaned spells")
		ClearSpellsFromTrackedActors()
		DirectorEndScene()
	endif
EndFunction

;Strip our abilities off the last-tracked actors. Used only on the rare reload
;path where the scene ended while the save was unloaded, so the per-actor loops
;can't remove themselves (their event registrations died with the reload).
Function ClearSpellsFromTrackedActors()
	if VoiceSpell && playerref && playerref.HasSpell(VoiceSpell)
		playerref.RemoveSpell(VoiceSpell)
	endif
	if !actorList ;NOT "== None": comparing a None array logs a cast error
		return
	endif
	int z = 0
	while z < actorList.length
		if actorList[z]
			if ExpressionsSpell && actorList[z].HasSpell(ExpressionsSpell)
				actorList[z].RemoveSpell(ExpressionsSpell)
			endif
			if SFXSpell && actorList[z].HasSpell(SFXSpell)
				actorList[z].RemoveSpell(SFXSpell)
			endif
			if ResistanceSpell && actorList[z].HasSpell(ResistanceSpell)
				actorList[z].RemoveSpell(ResistanceSpell)
			endif
			StorageUtil.SetIntValue(actorList[z], "SLOVE_TongueEquipped", 0) ;clear the tongue-equipped flag on game load (a save made mid-scene must not leave it stuck)
		endif
		z = z + 1
	endwhile
EndFunction

;-------- resistance state (written by SLOVE_Resistance in StorageUtil) --------
;consumed by SLOVE_Voice.ASLIsBroken() and SLOVE_Expressions.IsBroken(); both
;stay firewall-clean by reading through the Director rather than StorageUtil.
int Function GetResistance(actor char)
	return StorageUtil.GetIntValue(char, "SLOVE_Resistance", 100)
EndFunction

bool Function IsBroken(actor char)
	; gated on the master switch so disabling resistance also drops any stale
	; broken state (the engine is off, so broken points would never decay)
	return enableresistance == 1 && StorageUtil.GetIntValue(char, "SLOVE_BrokenPoints", 0) > 0
EndFunction

;------------------------- break / recover (the SLOVE_Break / SLOVE_Recover mod events) -------------------------
;A break ends when its hours have passed, scene or no scene, and other mods hear
;of it through SLOVE_Recover (docs/authors/integration.md; the rules and the two
;event names live in SLOVE_Utils). Nothing else of ours runs between scenes, so
;this script holds the clock: ONE game-time update, set for the break that runs
;out first. WatchBreaks runs on every game load (the registration is not trusted
;to survive one), whenever an actor breaks (our own SLOVE_Break) and from the
;update itself.
Function WatchBreaks()
	bool pcWasBroken = StorageUtil.GetIntValue(playerref, "SLOVE_BrokenPoints", 0) > 0
	float hoursLeft = SLOVE_Utils.SweepBroken()
	if pcWasBroken && StorageUtil.GetIntValue(playerref, "SLOVE_BrokenPoints", 0) <= 0 && SLOVE_Config.GetInt("resistance.scenestartnotification", 1) == 1
		Debug.Notification(SLOVE_Utils.Tr("You have recovered your composure"))
	endif
	if hoursLeft >= 0.0
		;a little past the hour, so the update finds the break over
		RegisterForSingleUpdateGameTime(hoursLeft + 0.02)
	endif
EndFunction

Event OnUpdateGameTime()
	WatchBreaks()
EndEvent

Event DirectorOnBreak(string eventName, string argString, float argNum, form sender)
	WatchBreaks()
EndEvent

;------------------------- external mute (the SLOVE_Mute_* mod events) -------------------------
;Public API for other mods (docs/authors/integration.md): take an actor's voice,
;and optionally their face, away from SLO VE for the current stage or for the rest
;of the scene. Sent FROM the actor, with the caller's name as the string:
;  akActor.SendModEvent("SLOVE_Mute_Stage", "MyMod")      until the stage changes
;  akActor.SendModEvent("SLOVE_Mute_Scene", "MyMod")      until the scene ends
;  akActor.SendModEvent("SLOVE_Unmute_Stage", "MyMod")    lift either one early
;  akActor.SendModEvent("SLOVE_Unmute_Scene", "MyMod")
;numArg >= 1 also hands over the face. Every event is written to the SLOVE log
;with its actor and caller, accepted or not.
;This script only receives the events, finds the actor's thread and logs; what a
;mute IS, when it has run out, and every StorageUtil key behind it live in
;SLOVE_Utils (shared by both script variants). The other half of the bookkeeping
;is the three per-thread marks set from the SexLab events below
;(SLOVE_Utils.MarkSceneStart / MarkSceneEnd / MarkStageStart).
Event DirectorOnMute(string eventName, string argString, float argNum, form sender)
	Actor a = sender as Actor
	if a == None
		SLOVE_Log.WriteLog("Mute : " + eventName + " caller='" + argString + "' IGNORED - no actor (send it from the actor: akActor.SendModEvent)", 1)
		return
	endif
	int thread = ActorThreadID(a)
	if thread < 0
		SLOVE_Log.WriteLog("Mute : " + eventName + " actor=" + a.GetDisplayName() + " caller='" + argString + "' IGNORED - the actor is not in a scene", 1)
		return
	endif
	int level = 1
	if argNum >= 1.0
		level = 2
	endif
	SLOVE_Utils.SetMute(a, thread, eventName == "SLOVE_Mute_Scene", level, argString)
	;a mute silences NOW, not from the next line: cut what this actor is in the
	;middle of saying. Stopping the line is all the mouth needs - AudioUtil fades
	;it shut as the line ends, where StopLipSync would freeze it mid-shape
	string channel = SLOVE_Utils.VoiceChannel(a)
	AudioUtil.StopChannel(channel)
	AudioUtil.StopChannel(channel + "_orgasm")
	SLOVE_Log.WriteLog("Mute : " + eventName + " actor=" + a.GetDisplayName() + " caller='" + argString + "' face=" + (level == 2) + " thread=" + thread, 0)
EndEvent

Event DirectorOnUnmute(string eventName, string argString, float argNum, form sender)
	Actor a = sender as Actor
	if a == None
		SLOVE_Log.WriteLog("Mute : " + eventName + " caller='" + argString + "' IGNORED - no actor (send it from the actor: akActor.SendModEvent)", 1)
		return
	endif
	string mutedBy = SLOVE_Utils.MutedBy(a)
	SLOVE_Utils.LiftMute(a, eventName == "SLOVE_Unmute_Scene")
	SLOVE_Log.WriteLog("Mute : " + eventName + " actor=" + a.GetDisplayName() + " caller='" + argString + "' (was muted by '" + mutedBy + "', mute level now " + SLOVE_Utils.MuteLevel(a, ActorThreadID(a)) + ")", 0)
EndEvent

;The id of the SexLab thread this actor is in a scene on, -1 when in none
int Function ActorThreadID(Actor a)
	SexLabThread t = Sexlab.GetThreadByActor(a)
	if !t
		return -1
	endif
	return t.GetThreadID()
EndFunction

;-------- broken-PC enjoyment-game block (called by SLOVE_Resistance) --------
;While the PC is broken she has no agency over the P+ enjoyment game: the two
;hotkeys are killed by flipping Config.GameEnabled (P+ re-checks it on every
;key press and VR gesture, so the flip bites mid-scene). bGameRequiredOnHighEnj
;must fall with the keys - P+ stalls the PLAYER's passive enjoyment above 80 on
;that raw setting (independent of GameEnabled) and the only way past 80 is the
;now-dead RaiseEnj minigame, so a broken PC would be stranded short of orgasm.
;P+ persists its settings to disk on every game save, so the user's original
;values are kept as global StorageUtil markers (set only for settings that were
;actually ON) and restored at scene end (SLOVE_Resistance.OnEffectFinish) or,
;after a crash/quit mid-block, by the Maintenance() net on the next load.
Function BlockEnjoymentKeys()
	sslSystemConfig cfg = SexLabUtil.GetConfig()
	if cfg == None
		return
	endif
	if cfg.GameEnabled && StorageUtil.GetIntValue(None, "SLOVE_EnjGameBlocked", 0) == 0
		StorageUtil.SetIntValue(None, "SLOVE_EnjGameBlocked", 1)
		cfg.GameEnabled = false
		printdebug("PC broken - enjoyment-game hotkeys disabled")
	endif
	if cfg.GameRequiredOnHighEnj && StorageUtil.GetIntValue(None, "SLOVE_EnjHighReqBlocked", 0) == 0
		StorageUtil.SetIntValue(None, "SLOVE_EnjHighReqBlocked", 1)
		cfg.GameRequiredOnHighEnj = false
		printdebug("PC broken - high-enjoyment minigame requirement lifted")
	endif
EndFunction

Function RestoreEnjoymentKeys()
	if StorageUtil.GetIntValue(None, "SLOVE_EnjGameBlocked", 0) == 0 && StorageUtil.GetIntValue(None, "SLOVE_EnjHighReqBlocked", 0) == 0
		return ;nothing was blocked
	endif
	sslSystemConfig cfg = SexLabUtil.GetConfig()
	if cfg == None
		return ;markers kept - restore is retried at the next scene end / game load
	endif
	if StorageUtil.GetIntValue(None, "SLOVE_EnjGameBlocked", 0) == 1
		cfg.GameEnabled = true
		StorageUtil.UnsetIntValue(None, "SLOVE_EnjGameBlocked")
		printdebug("Enjoyment-game hotkeys restored")
	endif
	if StorageUtil.GetIntValue(None, "SLOVE_EnjHighReqBlocked", 0) == 1
		cfg.GameRequiredOnHighEnj = true
		StorageUtil.UnsetIntValue(None, "SLOVE_EnjHighReqBlocked")
		printdebug("High-enjoyment minigame requirement restored")
	endif
EndFunction

Function Maintenance()

	SLOVE_Log.InitLog()  ; open the SLOVE user log (OnInit + every reload)
	;external mutes never survive a game load, and they go FIRST - before anything
	;below can yield to a mute a mod re-sends from its own load handler, which this
	;would then wipe. One bulk clear takes every SLOVE_Mute* value: the mutes on
	;every actor and the per-thread time marks they are judged against (real time
	;restarts with the game, so a mark from the last session means nothing now).
	int leftovermutes = SLOVE_Utils.ClearMutes()
	if leftovermutes > 0
		SLOVE_Log.WriteLog("Mute : game loaded - cleared " + leftovermutes + " leftover mute value(s)", 0)
	endif
	;re-probe AudioUtil's API on every load: this script is a ReferenceAlias, so a
	;cached probe is SAVED, and a player who upgrades AudioUtil mid-save would
	;otherwise keep the untagged fallback forever with nothing in the log to say so
	audioUtilTagAPI = 0
	;the label engine and the PPA readings are SLOVE.dll natives: without the DLL
	;nothing below works, so say so first (and at the first scene, in the console)
	NativesConsoleWarned = false ;a saved variable: re-armed per session, unlike the Mfg Fix one
	if !SLOVE_Utils.HasNatives()
		SLOVE_Utils.WritetoErrorlogs("Director", "SLOVE.dll is not loaded: no scene labels, no PPA readings. Reinstall SLO VE (the DLL is in its Core files) and check SLOVE.log and skse64.log in the SKSE logs folder")
	endif
	PerformInitialization()
	;Other Parameters
	InitializeDirectorConfigs()
	;say once per load which contact source this install has - the first thing to
	;check when "the thrust sounds / contact tongue / Fast labels" are missing
	if !HasInteractions
		SLOVE_Log.WriteLog("Director : SexLab P+ " + SLOVE_Utils.SexLabPPVersion() + " has no contact-detection API (it arrived in 2.19) - no physics labels, no thrust-paced or contact one-shot SFX, no live oral detection; stage tags drive everything", 0)
	endif


	;re-seed the face-owns-mouth marker from SLS's saved ahegao state so a save
	;made mid-ahegao keeps PC moans off the mouth after the reload (PlaySound
	;reads this marker per line; nothing is latched in the DLL).
	;Gated on SL Survival being loaded: _SLS_IsAhegaoing lives in the co-save and
	;outlives an SLS uninstall - honoring a stale 1 would permanently block the
	;player's lipsync. Without SLS any stale marker is cleared instead.
	if SLOVE_Utils.isDependencyReady("SL Survival.esp")
		StorageUtil.SetIntValue(playerref, "SLOVE_FaceOwnsMouth_SLS", StorageUtil.GetIntValue(None, "_SLS_IsAhegaoing", 0))
	else
		StorageUtil.UnsetIntValue(playerref, "SLOVE_FaceOwnsMouth_SLS")
	endif

	;fire the Mfg Fix NG round-trip probe in its own event stack (see
	;OnSLOVEMfgFixProbe) - the flag is pre-cleared so a repaired install stops warning
	StorageUtil.SetIntValue(None, "SLOVE_MfgFixBroken", 0)
	SendModEvent("SLOVE_MfgFixProbe")

	;breaks end on time, in a scene or not (see WatchBreaks): pick the clock back
	;up, with the player's break from a save older than 0.7.3 on the list
	SLOVE_Utils.IndexBroken(playerref)
	WatchBreaks()

	;enjoyment-game block net: a crash/quit while the broken-PC block was live
	;leaves the P+ settings flipped (and P+ saves them to disk on every game
	;save). If the markers are set and no player scene survived the load, hand
	;the settings back now; a save made mid-scene keeps the block until that
	;scene ends (SLOVE_Resistance restores in OnEffectFinish).
	if StorageUtil.GetIntValue(None, "SLOVE_EnjGameBlocked", 0) == 1 || StorageUtil.GetIntValue(None, "SLOVE_EnjHighReqBlocked", 0) == 1
		if SexLab == None || SexLab.GetThreadByActor(playerref) == None
			RestoreEnjoymentKeys()
		endif
	endif

Endfunction

Function PerformInitialization()
	; Register globally whenever the script is first initialized
	RegisterForTheEventsWeNeed()
	playerref = game.getplayer() ;player

	;Modules (SLO VE: both spells live in our own plugin)
	if SLOVE_Utils.isDependencyReady("SLOVE.esp")
		ExpressionsSpell = Game.GetFormFromFile(0x800, "SLOVE.esp") as Spell
		VoiceSpell = Game.GetFormFromFile(0x802, "SLOVE.esp") as Spell
		SFXSpell = Game.GetFormFromFile(0x805, "SLOVE.esp") as Spell
		ResistanceSpell = Game.GetFormFromFile(0x808, "SLOVE.esp") as Spell
		NpcSceneSpell = Game.GetFormFromFile(0x81E, "SLOVE.esp") as Spell ;anchor ability for NPC-only scenes
	endif

	if !ExpressionsSpell
		SLOVE_Utils.WritetoErrorlogs("Director", "Expressions Spell is Missing! Make Sure the Mod is properly installed and Plugin Enabled")
	endif

	if !VoiceSpell
		SLOVE_Utils.WritetoErrorlogs("Director", "Voice Spell is Missing! Make Sure the Mod is properly installed and Plugin Enabled")
	endif

	if !SFXSpell
		SLOVE_Utils.WritetoErrorlogs("Director", "SFX Spell is Missing! Make Sure the Mod is properly installed and Plugin Enabled")
	endif

	if SLOVE_Utils.isDependencyReady("devious devices - assets.esm")
		zad_DeviousGag = Game.GetFormFromFile(0x7EB8, "devious devices - assets.esm") as Keyword
	endif

	;Others
	if SLOVE_Utils.isDependencyReady("Schlongs of Skyrim.esp")
		schlongfaction = Game.GetFormFromFile(0xAFF8 , "Schlongs of Skyrim.esp") as Faction
	EndIf

	if SLOVE_Utils.isDependencyReady("TheNewGentleman.esp")
		TNG_Gentlewoman = Game.GetFormFromFile(0xFF8, "TheNewGentleman.esp") as Keyword
	endif
EndFunction

Function RegisterForTheEventsWeNeed()
	SLOVE_Log.WriteLog("Director : Registered For Events", 0)

	RegisterForModEvent("AnimationStart", "DirectorSceneStart")
	;presex: fires in sslThreadModel BEFORE the actors are stripped - the one
	;safe window for tongue-armor AddItem traffic (see DirectorSceneStarting)
	RegisterForModEvent("AnimationStarting", "DirectorSceneStarting")
	RegisterForModEvent("SexLabOrgasmSeparate", "DirectorOnOrgasm")
	RegisterForModEvent("StageStart", "DirectorStageStart")
	;deterministic scene-end: the OnUpdate poll is not a reliable end-detector
	;(RegisterForSingleUpdate dies on save/load and can be starved by script lag),
	;so end on SexLab's own AnimationEnd too - see DirectorSceneEnd
	RegisterForModEvent("AnimationEnd", "DirectorSceneEnd")
	;SexLab Survival owns the player's face during its ahegao. SLOVE_Expressions
	;pauses its own writes, but AudioUtil's lipsync would still drive (and then
	;zero) the mouth phonemes on every PC moan - block it for the duration.
	RegisterForModEvent("_SLS_AhegaoStateChange", "DirectorOnSLSAhegaoStateChange")
	;self-event: the Mfg Fix probe runs in its own stack so a missing script can
	;never disturb Maintenance (fired at the end of Maintenance on every load)
	RegisterForModEvent("SLOVE_MfgFixProbe", "OnSLOVEMfgFixProbe")
	;external mute API (other mods -> us) - see the block above DirectorOnMute
	RegisterForModEvent("SLOVE_Mute_Stage", "DirectorOnMute")
	RegisterForModEvent("SLOVE_Mute_Scene", "DirectorOnMute")
	RegisterForModEvent("SLOVE_Unmute_Stage", "DirectorOnUnmute")
	RegisterForModEvent("SLOVE_Unmute_Scene", "DirectorOnUnmute")
	;an actor broke: set the clock for the end of that break - see WatchBreaks
	RegisterForModEvent("SLOVE_Break", "DirectorOnBreak")

EndFunction

Event DirectorOnSLSAhegaoStateChange(string eventName, string argString, float argNum, form sender)
	;mark the player while SLS owns the face; PlaySound reads this per line
	StorageUtil.SetIntValue(playerref, "SLOVE_FaceOwnsMouth_SLS", (argNum >= 0.5) as int)
EndEvent

bool MfgFixConsoleWarned = false ;one console notice per session (log warns every load)
bool NativesConsoleWarned = false ;the same for a missing SLOVE.dll, re-armed in Maintenance
bool AudioTomlConsoleWarned = false ;one console notice per session: the AudioUtil.toml in effect is not SLO VE's

;Mfg Fix NG functional probe: write a phoneme through the exact API every SLO VE
;face write uses (MfgConsoleFuncExt) and read it back through what the jaw gate
;reads (MfgConsoleFunc). Catches Mfg Fix NG missing entirely, its DLL failing to
;load, and the OLD non-NG Mfg Fix - which HAS MfgConsoleFunc but not the Ext
;script, so mouths still move (lipsync is native) yet faces are never driven or
;reset. Runs in its own mod-event stack so a missing script only degrades this
;probe, never Maintenance.
;NG's GetPhoneme reads the mod-written TARGET bank (phoneme2), so a successful
;write reads back within a frame - no interpolation wait. What CAN produce a
;bogus 0 is contention on the player's face: a facegen rebuild right after load
;(RaceMenu-heavy setups) or another player-mouth mod (DBVO / PC-head-tracking
;voice systems) writing over the probe channel. Hence: probe phoneme 15 (W -
;nothing touches it outside a playing line), and require THREE zero reads
;before declaring the API broken - a dead install fails all three, a stomp or
;rebuild race passes a retry. (The v1 probe - channel 0, one attempt - false-
;alarmed on a working install in the field.) A 3% write is invisible.
Event OnSLOVEMfgFixProbe(string eventName, string argString, float argNum, form sender)
	Utility.Wait(2.0) ;let the load + post-load facegen rebuilds settle
	Actor probeActor = Game.GetPlayer()
	int attempt = 0
	bool sawZero = false
	while attempt < 3
		if attempt > 0
			Utility.Wait(1.5) ;fresh sample well clear of whatever stomped the last one
		endif
		MfgConsoleFuncExt.SetPhoneme(probeActor, 15, 3, 0.1) ;0.1 = near-instant per the API docs
		Utility.Wait(0.3) ;the write lands via a queued frame task
		int readBack = MfgConsoleFunc.GetPhoneme(probeActor, 15)
		;classic 3-arg restore: instant, and its speed-0 path also clears the
		;smooth-mode flag the Ext write set on the player
		MfgConsoleFunc.SetPhoneme(probeActor, 15, 0)
		if readBack >= 1
			StorageUtil.SetIntValue(None, "SLOVE_MfgFixBroken", 0)
			SLOVE_Log.WriteLog("Mfg Fix NG probe OK (phoneme round-trip = " + readBack + ", attempt " + (attempt + 1) + "/3)", 0)
			return
		endif
		sawZero = sawZero || readBack == 0
		attempt += 1
	endwhile
	if sawZero
		StorageUtil.SetIntValue(None, "SLOVE_MfgFixBroken", 1)
		SLOVE_Log.WriteLog("Mfg Fix NG is missing or not working: phoneme writes through MfgConsoleFuncExt did not read back (3 attempts). Faces cannot be driven or reset (stuck/deformed faces, tongues through closed lips). Install/update Mfg Fix NG and let it win its file conflicts.", 2)
	endif
	;every read negative = the player's face data was unreadable - no verdict
EndEvent

Function InitializeDirectorConfigs()

	enableprintdebug = SLOVE_Config.GetInt("director.printdebug", 0)
	if !SLOVE_Config.Available() && !WarnedConfigMissing
		;SLO VE: one warning per session, then run on defaults (fail-open getters)
		WarnedConfigMissing = true
		SLOVE_Utils.WritetoErrorlogs("Director", "TomlUtil API not found - SLOVE.toml cannot be read, running on defaults. Check the AudioUtil/TomlUtil installation.")
	endif

	enablevoice = SLOVE_Config.GetInt("director.enablevoice", 1)
	suppresssexlabvoice = SLOVE_Config.GetInt("director.suppresssexlabvoice", 1)
	enablesfx = SLOVE_Config.GetInt("sfx.enable", 1)
	enableExpressions = SLOVE_Config.GetInt("director.enableexpressions", 1)
	enablepcexpression = SLOVE_Config.GetInt("director.enablepcexpression", 1)
	enablefemalenpcexpression = SLOVE_Config.GetInt("director.enablefemalenpcexpression", 1)
	enablemalenpcexpression = SLOVE_Config.GetInt("director.enablemalenpcexpression", 1)
	enableresistance = SLOVE_Config.GetInt("resistance.enable", 1)
	resenablepc = SLOVE_Config.GetInt("resistance.enablepc", 1)
	resenablemalenpc = SLOVE_Config.GetInt("resistance.enablemalenpc", 1)
	resenablefemalenpc = SLOVE_Config.GetInt("resistance.enablefemalenpc", 1)
	resenablecreaturenpc = SLOVE_Config.GetInt("resistance.enablecreaturenpc", 1)
	usephysicslabels = SLOVE_Config.GetInt("director.usephysicslabels", 1)
	HasInteractions = SLOVE_Utils.HasInteractionAPI() ;cannot change while the game runs - probed here, not per poll
	;18 is the old 25 re-based for P+ 2.19: its speed is a ~0.25s average of the
	;motion, which sits below the near-instantaneous peak 2.18's velocity gave
	physicsfastvelocity = SLOVE_Config.GetFloat("director.physicsfastvelocity", 18.0)
	physicsslowfactor = SLOVE_Config.GetFloat("director.physicsslowfactor", 0.65)
	if physicsslowfactor > 1.0
		physicsslowfactor = 1.0
	elseif physicsslowfactor < 0.1
		physicsslowfactor = 0.1
	endif

	;NPC-only scene support. Default ON with conservative limits (near-player + capped).
	enablenpcscenes = SLOVE_Config.GetInt("director.enablenpcscenes", 1)
	npcscenedistance = SLOVE_Config.GetFloat("director.npcscenedistance", 2048.0)
	maxnpcscenes = SLOVE_Config.GetInt("director.maxnpcscenes", 3)
	InitializeStripConfig()
	printdebug(" enablenpcscenes :" + enablenpcscenes + " npcscenedistance :" + npcscenedistance + " maxnpcscenes :" + maxnpcscenes)

	printdebug(" enablevoice :" + enablevoice)
	printdebug(" enablesfx :" + enablesfx)
	printdebug(" enableExpressions :" + enableExpressions)
	printdebug(" enablepcexpression :" + enablepcexpression)
	printdebug(" enablefemalenpcexpression :" + enablefemalenpcexpression)
	printdebug(" enablemalenpcexpression :" + enablemalenpcexpression)
	printdebug(" usephysicslabels :" + usephysicslabels)
	printdebug(" physicsfastvelocity :" + physicsfastvelocity)
	printdebug(" physicsslowfactor :" + physicsslowfactor)

	;[milk] - Oninus Lactis NG nipple squirts (optional; off unless the mod is
	;present AND milk.enable = 1). MME is a further optional layer inside Lactate().
	milkenable = SLOVE_Config.GetInt("milk.enable", 1)
	if milkenable == 1 && SLOVE_Utils.isDependencyReady("OninusLactis.esp")
		if LactisQuest == none
			LactisQuest = Game.GetFormFromFile(0xD61, "OninusLactis.esp") as Quest
		endif
		if LactisQuest == none
			SLOVE_Utils.WritetoErrorlogs("Director", "OninusLactis.esp loaded but quest 0xD61 not found - milk disabled. Reinstall Oninus Lactis NG.")
			milkenable = 0
		endif
	else
		milkenable = 0
	endif
	UbeMilkLeak = none ;retired (MilkLeakForUBE); a 0.7.12 save still holds the shader
	if milkenable == 1
		milkchanceonorgasm = SLOVE_Config.GetInt("milk.chanceonorgasm", 50)
		milkchanceintense = SLOVE_Config.GetInt("milk.chanceintense", 20)
		milkchancenonintense = SLOVE_Config.GetInt("milk.chancenonintense", 8)
		milkrollinterval = SLOVE_Config.GetInt("milk.rollinterval", 10)
		milkmintime = SLOVE_Config.GetInt("milk.mintime", 4)
		milkmaxtime = SLOVE_Config.GetInt("milk.maxtime", 10)
		if milkmaxtime < milkmintime ;two separate settings: RandomInt needs them in order
			milkmaxtime = milkmintime
		endif
		milklevelintense = SLOVE_Config.GetInt("milk.levelintense", 2)
		milklevelnonintense = SLOVE_Config.GetInt("milk.levelnonintense", 1)
		milkrequirebarechest = SLOVE_Config.GetInt("milk.requirebarechest", 1)
		milkmmeminfullness = SLOVE_Config.GetInt("milk.mmeminfullness", 20)
		printdebug(" milk enabled: orgasm=" + milkchanceonorgasm + "% intense=" + milkchanceintense + "% nonintense=" + milkchancenonintense + "%")
	endif
endfunction

Event DirectorStageStart(string eventName, string argString, float argNum, form sender)
	SLOVE_Utils.MarkStageStart(argString as Int) ;EVERY thread's stage start - what stage mutes are judged against, so before anything that can yield
	printdebug("Director Stage Start Fired")
	if CurrentThread == none ;SLO VE: guard - stage events from scenes we never adopted
		return
	endif
	if argString as Int == CurrentThread.GetThreadID()

		while CurrentThread.GetStatus() == 2
			utility.wait(0.1)
		endwhile

		actorlist = currentthread.Getpositions()
		;SLO VE: re-broadcast for consumers; label refresh happens in OnUpdate via the id comparison
		SendModEvent("SLOVE_StageStart", argString)
	endif
EndEvent

;Presex preload - ASYNC FALLBACK. The primary preload is the SLOVE_ThreadHook blocking
;hook, which runs in SexLab's deterministic pre-strip window (OnAnimationStarting fires
;BEFORE UndressAndStripActors). This AnimationStarting mod event is async - it only
;*usually* beats the strip - so it stays as a backup for threads that started before the
;hook registered, or if the hook is somehow absent. A double-add is harmless
;(PreloadTongueArmors skips anything already carried).
Event DirectorSceneStarting(string eventName, string argString, float argNum, form sender)
	SLOVE_Utils.MarkSceneStart(argString as Int) ;EVERY thread's scene start (mute bookkeeping, see SLOVE_Utils)
	if SLOVE_Config.GetInt("expressions.enabletongue", 1) != 1
		return
	endif
	SexLabThread startingThread = Sexlab.GetThreadByActor(PlayerRef)
	if !startingThread
		return ;player scenes only, same as DirectorSceneStart
	endif
	PreloadTongueArmors(startingThread.GetPositions())
EndEvent

;NO-OP. The player's ONE rolled tongue is now pre-added by SLOVE_Expressions
;(InitializeAddNPCTongue), where the roll is known - so only the selected variant
;is given, not all ten. NPCs are never pre-added (an inventory add redresses them);
;they auto-add on equip. Kept - signature preserved - so the SLOVE_ThreadHook caller
;and any suspended save stack still resolve it. Scene-end cleanup still runs via
;RemoveTongueItems (which strips whatever the player is carrying).
Function PreloadTongueArmors(Actor[] positions)
EndFunction

;Director reacts when a sexlab scene start
Event DirectorSceneStart(string eventName, string argString, float argNum, form sender)
	SLOVE_Utils.MarkSceneStart(argString as Int) ;EVERY thread; AnimationStarting marked it already unless that event was lost
	;SLO VE is for handling player scenes only.

	printdebug("Sexlab Scene Detected")

	;faces are about to be driven - if the load-time Mfg Fix probe failed, say so
	;where the user is looking, once per session (scene start is safely past the
	;load path, where console printing is forbidden - see SLOVE_printdebug notes)
	if !MfgFixConsoleWarned && StorageUtil.GetIntValue(None, "SLOVE_MfgFixBroken", 0) == 1
		MfgFixConsoleWarned = true
		MiscUtil.PrintConsole("SLO VE: Mfg Fix NG is missing or not working - faces will stick or deform. Install/update Mfg Fix NG (details in SLOVE.0.log).")
	endif
	if !NativesConsoleWarned && !SLOVE_Utils.HasNatives()
		NativesConsoleWarned = true
		MiscUtil.PrintConsole("SLO VE: SLOVE.dll is not loaded - no scene labels, voices and SFX misfire. Reinstall SLO VE (details in SLOVE.0.log).")
	endif

	;whose AudioUtil.toml is in effect? SLO VE ships its own (the globals: voice_no_interrupt,
	;lipsync block categories, gag and tongue detection, distance attenuation) and it only
	;wins when SLO VE is installed after AudioUtil. AudioUtil's neutral copy has no
	;lipsync.block_categories key, SLO VE's always has one - that tells the two apart.
	;With the neutral copy in effect every new line cuts the one still playing (its
	;voice_no_interrupt is false): say so once per session, where the user is looking.
	if !AudioTomlConsoleWarned
		AudioTomlConsoleWarned = true
		if SLOVE_Config.Available() && !TomlUtil.HasKey("SKSE/Plugins/AudioUtil/AudioUtil.toml", "lipsync.block_categories")
			MiscUtil.PrintConsole("SLO VE: the AudioUtil.toml in effect is not SLO VE's - install SLO VE after AudioUtil (below it in MO2's left pane) so its config wins. Details in SLOVE.0.log.")
			SLOVE_Log.WriteLog("Config : the AudioUtil.toml in effect is AudioUtil's neutral one (no lipsync.block_categories key). SLO VE's AudioUtil globals are not applied: lipsync block categories, gag and tongue detection, distance attenuation, voice_no_interrupt. Let SLO VE's SKSE\\Plugins\\AudioUtil\\AudioUtil.toml win the file conflict (install SLO VE after AudioUtil).", 1)
		endif
	endif

	;Route THIS event by its OWN thread. An NPC-only scene is adopted for its ambient
	;voice / expressions / SFX / resistance even when the player is busy in a DIFFERENT
	;scene (e.g. a follower starts a scene nearby) - so concurrent NPC scenes are voiced
	;too. Only a thread that actually contains the player falls through to the
	;player-scene engine below.
	SexLabThread evThread = Sexlab.GetThread(argString as Int)
	if evThread && !evThread.HasPlayer()
		TryAdoptNpcScene(argString as Int)
		printdebug("NPC-only scene - handled via NPC-scene path")
		Return
	endif

	SexLabThread newThread = Sexlab.GetThreadByActor(PlayerRef)
	if !newThread
		printdebug("Scene does not involve player and no NPC thread resolved - ignored")
		Return
	endif

	;self-heal: if we still think a scene is running, decide whether this is a
	;duplicate AnimationStart for the SAME thread (ignore) or a NEW scene whose end
	;we missed. The OnUpdate poll can die (save/load, script lag, back-to-back
	;scenes), latching PlayerInScene true forever - the old guard only cleared it
	;when NO thread existed, so at a real new scene it never cleared and every
	;future scene was ignored. Re-adopting on a thread-id change is the safety net.
	if PlayerInScene
		if CurrentThread && newThread.GetThreadID() == CurrentThreadID
			printdebug("Same scene already adopted - ignoring duplicate AnimationStart")
			Return
		endif
		printdebug("Stale scene state (missed end) - reconciling before adopting the new scene")
		SkipTongueRemovalOnce = true ;the new scene's presex preload already ran - don't strip its tongue items
		DirectorEndScene()
	endif

	AdoptScene()
EndEvent

;Full scene setup: label init, spell (re)application, and the OnUpdate loop kick.
;Extracted so a mid-scene reload can re-run it - RegisterForSingleUpdate and the
;per-actor ability loops do not survive save/load. ApplySpells removes-then-adds
;each ability, so re-adopting restarts every actor's OnEffectStart cleanly.
Function AdoptScene()
	UpdateNow = true

	;Initialize Configs
	InitializeDirectorConfigs() ;SLO VE: cheap toml-cache reads; keeps live edits + Reload() effective per scene
	;the scene can be gone by the time the settings are read (cut short, or a save
	;loaded as it ended). Adopting None armed every engine on no scene at all:
	;SexLab's own voice left on, and a voice engine with no thread id to end on
	SexLabThread adopted = Sexlab.GetThreadByActor(PlayerRef)
	if !adopted
		AbandonAdoption("no live player scene")
		return
	endif
	isEnding = false
	PCInSex = true
	CurrentThread = adopted ;CURRENT THREAD
	CurrentThreadID = CurrentThread.GetThreadID()
	CurrentSceneID = CurrentThread.GetActiveScene()
	CurrentSceneName = SexlabRegistry.GetSceneName(CurrentSceneID)
	CurrentStageID = CurrentThread.GetActiveStage()
	CurrentStageNum = GetLegacyStageNum(CurrentSceneID, CurrentStageID)
	isAlmostFinalStage = isAlmostFinalStage()
	IsFinalStage = IsFinalStage()
	LastLabelUpdateTime = CurrentThread.GetTimeTotal()
	LastPhysicsLabelTime = 0
	actorList = CurrentThread.GetPositions()
	PCPosition = CurrentThread.GetPositionIdx(Playerref)
	;SLO VE: no foreplay / linear-scene / custom-scene / orgasm choreography - dropped
	PlayerInScene = true
	StripReset = true ;procedural stripping: per-position state starts over
	UpdateLabelsArr(CurrentSceneID , CurrentStageNum )
	;initialize variables
	PCisAggressor = PCisAggressor()
	AllFemale = AllFemale()
	PCisReceiving = playerref == actorList[0]
	PCisVictim = PCisVictim()

	int statusfailsafe = 0
	while CurrentThread.GetStatus() == 2 && statusfailsafe < 100 ;cap: a thread stuck registering must not pin UpdateNow true forever
		utility.wait(0.1)
		statusfailsafe = statusfailsafe + 1
	endwhile

	SwapSceneArmor()
	if !PlayerInScene
		;its teardown has run while we waited above: the engines must not start on it.
		;Nothing to undo here - only DirectorEndScene lowers the flag, and it takes
		;everything set above (CurrentThread, PCInSex) down in the same step
		AbandonAdoption("it ended while it was being adopted")
		return
	endif
	ApplySpells()
	SendModEvent("SLOVE_SceneStart", CurrentThreadID as string)
	printdebug("CurrentThread :" + CurrentThread)
	printdebug("CurrentSceneID :" + CurrentSceneID)
	printdebug("CurrentStageID :" + CurrentStageID)
	printdebug("actorList :" + actorList)
	printdebug("Scene start")
	NextMilkRollTime = CurrentThread.GetTimeTotal() + milkrollinterval
	UpdateNow = false
	RegisterForSingleUpdate(0.1)
EndFunction

;AdoptScene found no scene, or lost it on the way. Leaves this script "not in a
;scene": on the reload path PlayerInScene is still up from the save, and with no
;update loop started nothing else would ever take it down
Function AbandonAdoption(string why)
	UpdateNow = false
	printdebug("Scene not adopted - " + why)
	if PlayerInScene
		ClearSpellsFromTrackedActors()
		DirectorEndScene()
	endif
EndFunction

Event DirectorOnOrgasm(Form actorRef, Int thread)
	;SLO VE: re-broadcast only. Current consumers (voice/expressions ports) still
	;register the raw SexLabOrgasmSeparate event themselves; SLOVE_Orgasm exists so
	;future framework adapters (OStim) can feed consumers without raw SLPP events.
	if CurrentThread && thread == CurrentThreadID
		float actorid = 0.0
		if actorRef
			actorid = actorRef.GetFormID() as float
		endif
		SendModEvent("SLOVE_Orgasm", thread as string, actorid)

		;milk: any orgasm in the player's scene may trigger a nipple squirt.
		;Orgasm squirts are always the intense level (ported Hentairim behavior).
		;After the re-broadcast - PlayNippleSquirt is latent and must not delay it.
		if milkenable == 1 && Utility.RandomInt(1, 100) <= milkchanceonorgasm
			Lactate(true)
		endif
	endif
endevent


;deterministic scene-end: end the tracked scene the moment SexLab fires
;AnimationEnd instead of waiting for the OnUpdate poll to notice the thread is
;gone (the poll can be dropped by save/load or script lag, stranding
;PlayerInScene true and blocking every future scene). Guarded to our thread;
;DirectorEndScene is re-entry safe so the poll can't double-fire behind this.
Event DirectorSceneEnd(string eventName, string argString, float argNum, form sender)
	SLOVE_Utils.MarkSceneEnd(argString as Int) ;EVERY thread's end: a mute older than this is not the next scene's
	if PlayerInScene && argString as Int == CurrentThreadID
		printdebug("AnimationEnd for tracked scene - ending")
		DirectorEndScene()
	endif
EndEvent

;one-shot flag consumed by DirectorEndScene: set true by the stale-scene reconcile
;path so that teardown skips tongue-item removal (the next scene's presex preload
;already ran for shared actors). A script bool instead of a function parameter -
;changing DirectorEndScene's SIGNATURE mid-playthrough breaks loading a save that
;has a suspended stack in it, so the signature must stay () forever.
bool SkipTongueRemovalOnce = false
Function DirectorEndScene()
	;re-entry guard: both the OnUpdate poll and the AnimationEnd hook can reach here.
	;Clear PlayerInScene FIRST - before any external call. The StopGroup calls below
	;unlock the script, so a second caller (OnUpdate poll vs AnimationEnd hook) must
	;find the flag already down; otherwise it slips past the guard mid-teardown and
	;double-fires (double 3s end-window, duplicate SLOVE_SceneEnd). Read-then-clear
	;with no external call between is atomic, so exactly one caller wins.
	if !PlayerInScene
		return
	endif
	PlayerInScene = false
	bool removeTongues = !SkipTongueRemovalOnce ;consume the one-shot skip flag (set by the stale-scene reconcile path)
	SkipTongueRemovalOnce = false
	;SLO VE: no StopAnimation/armor/scaling/speed restore - the only end path here is
	;the OnUpdate poll after the thread already ended
	isEnding = true
	;ALL of this scene's state goes down here, before the first external call.
	;Every call below unlocks the script, and the next scene's AnimationStart can
	;run AdoptScene in that gap. State cleared after it (CurrentThread used to be,
	;past the tongue and armor traffic) took the NEW scene's with it: SexLab's own
	;voice was then never silenced, and the voice engine read thread id -1 and
	;never heard its scene end
	PCInSex = false
	IdleLabelStamp -= 1.0 ;0 here missed a scene that ended with the stamp still 0
	LastLabelUpdateTime = IdleLabelStamp
	LastPhysicsLabelTime = 0
	int endedThreadID = CurrentThreadID
	CurrentThread = none
	CurrentSceneID = ""
	CurrentSceneName = ""
	CurrentStageID = ""
	CurrentStageNum = 0
	updaterate = 0.5
	;mute on scene end: a moan/line/SFX started just before the scene ended would
	;otherwise keep playing over the aftermath. Stop the ambient/mundane groups
	;immediately, but leave the *_high voice groups (orgasm lines play there at
	;priority>1) for SLOVE_Voice.RemoveTracker to ring out briefly - cutting the
	;climax cry the instant the scene ends is why the Orgasm folder seemed silent.
	;The ejaculation one-shot plays on sfx_climax for the same reason (SexLab P+'s
	;Legacy climax type fires it inside EndAnimation) and is not stopped here either.
	AudioUtil.StopGroup("pc_low")
	AudioUtil.StopGroup("partner_low")
	AudioUtil.StopGroup("sfx")
	AudioUtil.StopGroup("oneshot")
	SLOVE_Utils.MarkSceneEnd(endedThreadID) ;the poll path gets here without an AnimationEnd event

	;take the pre-added tongue armors back off - they must not persist between
	;scenes. RemoveItem is inventory traffic, but at scene end that is harmless
	;(the actors are redressing anyway). Skipped (false) only on the stale-scene
	;reconcile path, where the NEXT scene's presex preload has already run for
	;shared actors (the player always is one)
	if removeTongues
		RemoveTongueItems()
	endif
	StripSceneEnd() ;before the armor swap goes back: a stripped stand-in is re-equipped, then exchanged
	RestoreSceneArmor()

	SendModEvent("SLOVE_SceneEnd", endedThreadID as string)

	;SLO VE: expressions module resets faces itself (OnEffectFinish); keep the original
	;3s end-window so consumers can observe the AnimationisEnding() latch, then clear it
	utility.wait(3)
	isEnding = false

	printdebug("SLO VE Director Scene END")

endfunction

;scene-end counterpart of DirectorSceneStarting: remove ALL ten pre-added SLOVE
;tongue armors from the scene's actors (worn ones are auto-unequipped by
;RemoveItem; SLOVE_Expressions has already unequipped ours in OnEffectFinish)
Function RemoveTongueItems()
	if !actorList ;NOT "== None": comparing a None array logs a cast error
		return
	endif
	int removed = 0
	int z = 0
	while z < actorList.Length
		Actor pos = actorList[z]
		if pos
			StorageUtil.SetIntValue(pos, "SLOVE_TongueEquipped", 0) ;clear the tongue-equipped flag at scene end
			int t = 0
			while t < 10
				;SLOVE_Tongue{t+1}Armor = 0x000813 + t
				Form tongueItem = Game.GetFormFromFile(0x000813 + t, "SLOVE.esp")
				if tongueItem
					int cnt = pos.GetItemCount(tongueItem)
					if cnt > 0
						pos.RemoveItem(tongueItem, cnt, abSilent = true)
						removed += cnt
					endif
				endif
				t += 1
			endwhile
		endif
		z += 1
	endwhile
	printdebug("SCENE-END tongue cleanup: items_removed=" + removed)
EndFunction

;-------- armor swap (director.enablearmorswap; port of Hentairim's RunThreadControl step) --------
;The player wears the scene version of every armor SLOVE/ArmorSwapping.json
;lists, from scene start to scene end. The exchange itself, its file and its
;state are SLOVE_Utils.SwapArmor / RestoreArmor (shared by both variants); this
;block only decides WHEN. The two functions are the same in both variants.
;
;Called from AdoptScene once the scene is set up: the framework has stripped by
;then, so what the player still wears is what the scene leaves on, and a listed
;armor the strip took off is simply not there to swap. A scene adopted again
;after a game load finds the swap written on the player and does nothing.
Function SwapSceneArmor()
	if SLOVE_Config.GetInt("director.enablearmorswap", 0) != 1
		return
	endif
	int swapped = SLOVE_Utils.SwapArmor(playerref)
	printdebug("Armor swap : " + swapped + " armor(s) exchanged for the scene")
	if !PlayerInScene
		;the scene ended while the swap was running (every equip call lets other
		;events in): its restore has come and gone, so undo what was swapped since
		SLOVE_Utils.RestoreArmor(playerref)
	endif
EndFunction

;Called from DirectorEndScene. Not behind the switch: whatever is swapped goes
;back, also when the option was turned off mid-scene. The armor taken off at
;scene start was never on the framework's strip list, so its redress and this
;do not undo each other. A stand-in that a later stage stripped comes back with
;that redress and is replaced here, when this runs after it. That holds on the
;AnimationEnd path (the framework sends the event once every actor is reset),
;NOT on the P+ OnUpdate poll: GetThreadByActor stops answering the moment the
;thread starts ending, so the poll can get here before or during the redress
;(open, see the armor swap entry in CLAUDE.md).
Function RestoreSceneArmor()
	int restored = SLOVE_Utils.RestoreArmor(playerref)
	if restored > 0
		printdebug("Armor swap : " + restored + " armor(s) put back on")
	endif
EndFunction

;-------- procedural stripping ([strip]; SLOVE_Strip is the framework-free half) --------
;Take off only what lies on the body zone an act uses, when the act begins, and
;put it back at scene end. SLOVE.dll names the armors (it reads the worn meshes),
;SLOVE_Strip unequips and remembers them; this block decides WHEN, once per
;update tick, for every position of the player's scene:
;  - a zone Accurate Penetration measures something in comes off at once
;  - a zone the stage's labels name comes off when any contact is measured in the
;    scene (PPA depth, or the framework's own contact detector), or after
;    strip.contactwait seconds of the stage without one, or at stage start when
;    nothing can measure (and with contactwait = 0)
;A zone is worked once per actor per scene; nothing goes back on before the end.
;Everything from here to "procedural stripping, the framework's part" is the same
;in both variants: edit both together.
int stripenable
float stripreach
float stripcontactwait
int stripbreasts
int stripmouth
int stripredress
int stripkeepslots ;slot mask from strip.keepslots
bool StripReset ;a scene was adopted: the three per-position arrays below start over
Actor[] StripCast ;who the per-position entries were made for
int[] StripDone ;zones handled this scene (the actor's SLOVE_StripZones key, cached); -1 = never strip this position
int[] StripAnatomy ;0 not asked, 1 has a penis, -1 has none, 2 wears the framework's strap-on

Function InitializeStripConfig()
	stripenable = SLOVE_Config.GetInt("strip.enable", 1)
	if stripenable == 1 && !SLOVE_Strip.Available()
		stripenable = 0
		SLOVE_Utils.WritetoErrorlogs("Director", "strip.enable = 1 needs SLOVE.dll 0.7.17 or newer - procedural stripping is off. Reinstall SLO VE (the DLL is in its Core files).")
	endif
	stripreach = SLOVE_Config.GetFloat("strip.reach", 3.0)
	if stripreach < 0.0
		stripreach = 0.0
	endif
	stripcontactwait = SLOVE_Config.GetFloat("strip.contactwait", 5.0)
	stripbreasts = SLOVE_Config.GetInt("strip.breasts", 1)
	stripmouth = SLOVE_Config.GetInt("strip.mouth", 1)
	stripredress = SLOVE_Config.GetInt("strip.redress", 1)
	stripkeepslots = SLOVE_Strip.SlotMask(SLOVE_Config.GetString("strip.keepslots", ""))
	printdebug(" strip enable :" + stripenable + " reach :" + stripreach + " contactwait :" + stripcontactwait + " breasts :" + stripbreasts + " mouth :" + stripmouth + " redress :" + stripredress + " keepslots mask :" + stripkeepslots)
EndFunction

;What the labels of position z call for, as SLOVE_Strip zone bits plus 32 = "this
;position's own genitals" (StripResolve turns that into the penis or the vagina
;zone). Own variables only: no call leaves the script.
int Function StripLabelZones(int z)
	if z >= PenetrationLabelarr.Length || z >= PenisActionLabelarr.Length || z >= Stimulationlabelarr.Length || z >= OralLabelarr.Length
		return 0
	endif
	int zones = 0
	string pen = PenetrationLabelarr[z]
	if pen == "SVP" || pen == "FVP" || pen == "SCG" || pen == "FCG" || pen == "SDP" || pen == "FDP"
		zones += 1
	endif
	if pen == "SAP" || pen == "FAP" || pen == "SAC" || pen == "FAC" || pen == "SDP" || pen == "FDP"
		zones += 2
	endif
	;every penis action label is this position's own penis in use (DV DA MF HJ FJ
	;TF), every stimulation label its genitals being licked, fingered or fisted
	string act = PenisActionLabelarr[z]
	string stim = Stimulationlabelarr[z]
	if (act != "" && act != "LDI") || stim == "SST" || stim == "FST" || stim == "BST"
		zones += 32
	endif
	;a mouth at work: blowjob, cunnilingus, rimjob. Not a kiss (KIS), which would
	;pull a helmet for a peck. A tongue in that mouth is never taken (the DLL knows one).
	if stripmouth == 1
		string oral = OralLabelarr[z]
		if oral == "SBJ" || oral == "FBJ" || oral == "CUN" || oral == "RIM"
			zones += 16
		endif
	endif
	;the chest of whoever gives the titfuck: position 0, as ActorIsgivingtitfuck reads it
	if stripbreasts == 1 && z == 0
		int other = 1
		while other < PenisActionLabelarr.Length
			if PenisActionLabelarr[other] == "STF" || PenisActionLabelarr[other] == "FTF"
				zones += 8
				other = PenisActionLabelarr.Length
			endif
			other += 1
		endwhile
	endif
	return zones
EndFunction

;What Accurate Penetration measures inside this actor right now. Cache reads.
int Function StripPPAZones(Actor pos)
	float[] snap = SLOVE_PPA.GetSnapshot(pos)
	if snap.Length < 5 || snap[0] <= 0.0
		return 0
	endif
	;[3] one bit per partner's site, [4] the actor's own (a toy, fingers): site 1 = mouth, 2 = anus, 3 = vagina, 4 = both
	int sites = snap[3] as int
	int own = snap[4] as int
	int zones = 0
	if Math.LogicalAnd(sites, 8) != 0 || Math.LogicalAnd(sites, 16) != 0 || own == 3 || own == 4
		zones += 1
	endif
	if Math.LogicalAnd(sites, 4) != 0 || Math.LogicalAnd(sites, 16) != 0 || own == 2 || own == 4
		zones += 2
	endif
	if stripmouth == 1 && Math.LogicalAnd(sites, 2) != 0
		zones += 16
	endif
	return zones
EndFunction

;32 ("own genitals") becomes the penis zone or the vagina zone, and a position the
;framework gave a strap-on keeps its pelvis dressed: the strap-on sits on it.
;Anatomy costs calls out of the script, so it is asked once per position.
int Function StripResolve(Actor pos, int z, int zones)
	if Math.LogicalAnd(zones, 39) == 0 ;1 + 2 + 4 + 32: nothing at the pelvis
		return zones
	endif
	if StripAnatomy[z] == 0
		if IsUsingStrapon(pos)
			StripAnatomy[z] = 2
		elseif StripHasPenis(pos)
			StripAnatomy[z] = 1
		else
			StripAnatomy[z] = -1
		endif
	endif
	if StripAnatomy[z] == 2
		return Math.LogicalAnd(zones, 24) ;chest and mouth
	endif
	if Math.LogicalAnd(zones, 32) != 0
		zones -= 32
		if StripAnatomy[z] == 1
			zones = Math.LogicalOr(zones, 4)
		else
			zones = Math.LogicalOr(zones, 1)
		endif
	endif
	return zones
EndFunction

;Does what comes off this actor go back on at scene end? The framework's own rule
;for a victim, asked while the scene still runs (at its end nobody answers).
bool Function StripMayRedress(Actor pos)
	if stripredress != 1
		return false
	endif
	return !isVictim(pos) || Sexlab.Config.RedressVictim
EndFunction

;Called from OnUpdate on every tick of the player's scene.
Function StripPass()
	if stripenable != 1 || !PlayerInScene || CurrentThread == none || !actorList
		return
	endif
	;one copy for the whole pass: every call out of the script lets DirectorStageStart
	;in, which replaces actorList (a shorter one would be read past its end below)
	Actor[] cast = actorList
	int n = cast.Length
	if n > 8
		n = 8 ;the two arrays below; SexLab seats five
	endif
	if StripReset || StripDone.Length != n
		StripReset = false
		StripCast = PapyrusUtil.ActorArray(n)
		StripDone = PapyrusUtil.IntArray(n)
		StripAnatomy = PapyrusUtil.IntArray(n)
	endif

	bool ppa = SLOVE_PPA.IsConnected()
	bool live = StripContactLive()
	;with nothing to measure contact, or no patience for it, the labels are acted on at once
	bool labelsDue = (!ppa && !live) || stripcontactwait <= 0.0 || (GetTimeTotal() - LastLabelUpdateTime) >= stripcontactwait

	;pass 1: what every position needs, and whether anything is in contact
	int[] byLabel = new int[8]
	int[] byPPA = new int[8]
	bool contact = false
	Keyword npcType = none
	int z = 0
	while z < n
		Actor pos = cast[z]
		if !PlayerInScene
			return ;ended while a call was out: the thread is gone, nothing was taken yet
		endif
		if pos
			if StripCast[z] != pos
				;a position we have not met this scene (a mid-scene reload keeps the key)
				StripCast[z] = pos
				StripAnatomy[z] = 0
				;HasKeyword, not HasKeywordString: the SKSE one reads the form's own
				;keyword list, and an actor reference has none (it would call everyone a creature)
				if npcType == none
					npcType = Keyword.GetKeyword("ActorTypeNPC")
				endif
				if npcType == none || pos.HasKeyword(npcType)
					StripDone[z] = SLOVE_Strip.DoneZones(pos)
				else
					StripDone[z] = -1 ;a creature wears nothing
				endif
			endif
			if StripDone[z] != -1
				if ppa
					byPPA[z] = Math.LogicalAnd(StripResolve(pos, z, StripPPAZones(pos)), Math.LogicalNot(StripDone[z]))
					if byPPA[z] != 0
						contact = true
					endif
				endif
				int labelZones = StripLabelZones(z)
				if labelZones != 0
					labelZones = Math.LogicalAnd(StripResolve(pos, z, labelZones), Math.LogicalNot(StripDone[z]))
					byLabel[z] = labelZones
					;the framework's detector is only asked while a labelled zone is still dressed
					if labelZones != 0 && !contact && !labelsDue && live && StripContactZones(pos) != 0
						contact = true
					endif
				endif
			endif
		endif
		z += 1
	endwhile

	;pass 2: uncover
	z = 0
	while z < n
		int want = byPPA[z]
		if labelsDue || contact
			want = Math.LogicalOr(want, byLabel[z])
		endif
		if !PlayerInScene
			return ;ended while a call was out; what came off before is already back on
		endif
		if want != 0 && cast[z]
			Actor who = cast[z]
			int took = SLOVE_Strip.Uncover(who, want, stripreach, stripkeepslots, StripMayRedress(who))
			if took >= 0
				StripDone[z] = Math.LogicalOr(StripDone[z], want)
			endif
			if took > 0
				printdebug("Strip : " + took + " item(s) off " + who.GetDisplayName() + " for zones " + want)
			endif
			if !PlayerInScene
				;the scene ended while the items came off (every equip call lets other
				;events in): its restore has come and gone, so put this actor's back
				SLOVE_Strip.Restore(who)
				return
			endif
		endif
		z += 1
	endwhile
EndFunction

;Called from DirectorEndScene. Not behind the switch: whatever came off goes back
;on, also when the option was turned off mid-scene.
Function StripSceneEnd()
	int put = SLOVE_Strip.RestoreAll()
	if put > 0
		printdebug("Strip : " + put + " item(s) put back on")
	endif
EndFunction

;-------- procedural stripping, the framework's part (differs per variant) --------
;Can SexLab P+ measure contact right now (2.19's detector, registered)?
bool Function StripContactLive()
	return InteractionsLive()
EndFunction

;Is this position in a contact that needs a zone uncovered? StripPass only asks
;while StripContactLive() is true; the guard is repeated here because the call
;below does not exist before P+ 2.19. Indices: SexLab P+ 2.19's InterType order.
int Function StripContactZones(Actor pos)
	if !InteractionsLive()
		return 0
	endif
	bool[] f = CurrentThread.GetInteractionFlags(pos)
	if f.Length < 27
		return 0
	endif
	int zones = 0
	if f[24] ;pVaginal
		zones += 1
	endif
	if f[26] ;pAnal
		zones += 2
	endif
	;gives vaginal / anal, or its genital is sucked, deepthroated, handled, footed
	if f[23] || f[25] || f[18] || f[20] || f[10] || f[8] ;aVaginal aAnal pOral pDeepthroat pHandJob pFootJob
		zones += 32
	endif
	if f[17] || f[19] || f[15] ;aOral aDeepthroat aLickingShaft: its mouth is at work
		zones += 16
	endif
	return zones
EndFunction

bool Function StripHasPenis(Actor pos)
	return HasPenis(pos)
EndFunction
;-------- procedural stripping END --------

Bool Function AnimationisEnding()
	return isEnding
EndFunction

Event OnUpdate()

	if !PlayerInScene
		;AnimationEnd has ended the scene (DirectorSceneEnd): nothing left to watch.
		;With the next scene's thread already setting up, the test below kept this
		;loop running on a CurrentThread that is gone
		return
	endif

	if	!Sexlab.GetThreadByActor(PlayerRef) ;CURRENT THREAD
		printdebug("-------------End Scene-------------------.")
		DirectorEndScene()
		return
	endif

	printdebug("---Updating---")
	;SLO VE: hotkeys, stage advancing, linear/extend/counter-rape choreography dropped

	;=== Scene or Stage update check ===
	if UpdateNow || currentSceneID != CurrentThread.GetActiveScene() || CurrentStageID != CurrentThread.GetActiveStage()
		printdebug("Updating labels: Scene or Stage changed.")
		currentSceneID = CurrentThread.GetActiveScene()
		CurrentSceneName = SexlabRegistry.GetSceneName(CurrentSceneID)
		CurrentStageID = CurrentThread.GetActiveStage()
		CurrentStageNum = GetLegacyStageNum(CurrentSceneID, CurrentStageID)
		isAlmostFinalStage = isAlmostFinalStage()
		IsFinalStage = IsFinalStage()
		updatelabelsarr(CurrentSceneID, CurrentStageNum)

		if enablesfx == 1
			LoadSchlongAdjustment() ;reapply saved SOSBend calibrations (SLOVE_SFX adaptive velocity)
		endif

		LastLabelUpdateTime = CurrentThread.GetTimeTotal()
		UpdateNow = false
	elseif usephysicslabels == 1 && CurrentThread.GetStatus() == 3 && InteractionsLive()
		;contacts and thrust speed change mid-stage - refresh labels from physics and
		;signal opted-in consumers through the physics-time bump; the stage latch
		;(LastLabelUpdateTime) must only move on real stage changes
		if ApplyPhysicsLabels()
			LastPhysicsLabelTime = CurrentThread.GetTimeTotal()
		endif
	endif

	;=== an external mute was just lifted: keep SexLab's own voice silenced ===
	;(why, and for how long: SLOVE_Utils.MuteJustLifted)
	if SLOVE_Utils.MuteJustLifted()
		SuppressSexLabVoice()
	endif

	;=== milk: periodic lactation roll while the PC is being penetrated ===
	;(physics-aware for free: the penetration label read here is the overlaid
	;array, so the intense/soft split follows measured thrust speed when SLPP
	;interactions are registered, tags otherwise)
	if milkenable == 1 && CurrentThread.GetTimeTotal() >= NextMilkRollTime
		NextMilkRollTime = CurrentThread.GetTimeTotal() + milkrollinterval
		string milklbl = GetPenetrationLabel(playerref)
		if milklbl != "LDI" && milklbl != ""
			;the Hentairim original compared this prefix against lowercase "f" -
			;case-sensitive ==, so its penetration rolls always read as non-intense
			bool milkintense = StringUtil.Substring(milklbl, 0, 1) == "F"
			int milkchance = milkchancenonintense
			if milkintense
				milkchance = milkchanceintense
			endif
			if Utility.RandomInt(1, 100) <= milkchance
				Lactate(milkintense)
			endif
		endif
	endif

	;=== procedural stripping: uncover what the running act needs ===
	StripPass()

	;=== Continue Scene or End ===

	RegisterForSingleUpdate(updaterate)

endEvent

bool function isUpdating()
	return updatenow
endfunction

;------------------------------ MILK (Oninus Lactis NG + optional MME) ------------------------------
;Player-only, like the Hentairim original (its per-actor trigger spell also
;always squirted the player). Triggers: any orgasm in the scene (intense), and
;the periodic penetration roll in OnUpdate above.

Bool Function HasMME()
	return SLOVE_Utils.isDependencyReady("MilkModNEW.esp")
endfunction

Bool Function CanLactate()
	if milkenable != 1 || LactisQuest == none
		return false
	endif
	;bare-chest gate: biped slot 32 (body) occupied counts as covered. Simpler
	;than Hentairim's BoobCovers.json slot/name lists; toggle via the toml.
	if milkrequirebarechest == 1 && playerref.GetWornForm(0x4) != none
		return false
	endif
	return true
endfunction

Function Lactate(Bool IsIntense)
	if !CanLactate()
		return
	endif
	int lactatetime = Utility.RandomInt(milkmintime, milkmaxtime)
	int lactatelevel = milklevelnonintense
	if IsIntense
		lactatelevel = milklevelintense
	endif

	;----- Milk Mod Economy (MME) integration -----
	;When MME is installed AND actually tracking this actor, the squirt is driven
	;by the milkmaid's reserve: no squirt when she is nearly empty, and squirting
	;drains what she has. A reserve of milkMax <= 0 means MME is NOT managing this
	;actor (she isn't a registered milkmaid), so the gate must NOT apply - else a
	;player who merely has MME installed would get fullness 0 and never squirt.
	;MME_Storage calls are global functions - they resolve lazily, so this is
	;safe to compile against with MME absent at runtime (guarded by HasMME).
	bool isMME = HasMME()
	if isMME
		float milkMax = MME_Storage.getMilkMaximum(playerref)
		if milkMax > 0.0
			int fullness = Math.Ceiling(MME_Storage.getMilkCurrent(playerref) / milkMax * 100)
			if fullness <= milkmmeminfullness
				printdebug("Milk: MME fullness " + fullness + "% at/below " + milkmmeminfullness + "% - skipping squirt")
				return
			endif
		else
			;MME present but not managing this actor - squirt normally, don't drain
			isMME = false
		endif
	endif

	OninusLactis squirtScript = LactisQuest as OninusLactis
	if squirtScript == none
		SLOVE_Utils.WritetoErrorlogs("Director", "OninusLactis quest script missing - reinstall Oninus Lactis NG")
		return
	endif
	printdebug("Milk: nipple squirt time=" + lactatetime + "s level=" + lactatelevel + " intense=" + IsIntense)
	squirtScript.PlayNippleSquirt(playerref, lactatetime, lactatelevel)

	if isMME
		DrainMMEMilkForSquirt(lactatetime, lactatelevel)
	endif
EndFunction

;Retired in 0.7.13, body-only, kept for save compatibility (a 0.7.12 save can hold a
;stack in it). 0.7.12 swapped Oninus Lactis's CBBE-layout nipple leak for a UBE-layout
;copy on a UBE player; Oninus Lactis NG 2.2.1 picks the UBE texture itself, for every
;actor and every squirt, so SLO VE no longer touches the leak.
Function MilkLeakForUBE(OninusLactis squirtScript, int lactatetime)
EndFunction

;Drain the MME reserve proportionally to the squirt: a random 20-50% of current
;milk, scaled down for softer levels and shorter squirts. Ported unchanged from
;Hentairim DrainMMEMilkForSquirt.
Function DrainMMEMilkForSquirt(int lactatetime, int lactatelevel)
	Float curMilk = MME_Storage.getMilkCurrent(playerref)

	Float basePct = Utility.RandomFloat(0.20, 0.50)

	;intensityScale in [0..1]: non-intense squirts drain less than intense ones
	Float intensityScale = 1.0
	if milklevelintense > 0
		intensityScale = (lactatelevel as Float) / (milklevelintense as Float)
		if intensityScale < 0.0
			intensityScale = 0.0
		elseif intensityScale > 1.0
			intensityScale = 1.0
		endif
	endif

	;timeScale in [0.25..1.0]: longer squirts drain more
	Float timeScale = 1.0
	if milkmaxtime > 0
		timeScale = (lactatetime as Float) / (milkmaxtime as Float)
		if timeScale < 0.25
			timeScale = 0.25
		elseif timeScale > 1.0
			timeScale = 1.0
		endif
	endif

	Float drain = curMilk * basePct * intensityScale * timeScale
	if drain > curMilk
		drain = curMilk
	elseif drain < 0.0
		drain = 0.0
	endif

	if drain > 0.0
		MME_Storage.changeMilkCurrent(playerref, 0.0 - drain, false)
		printdebug("Milk: MME drained " + drain + " (was " + curMilk + ")")
	endif
EndFunction

;Console test hook ('slovetest milk [1]'): force a nipple squirt on the player,
;bypassing the scene orgasm/penetration triggers, so [milk] levels and chances can be
;tuned without playing out a scene. Still honours the real gates (milk.enable,
;OninusLactis present, bare-chest) and prints which one blocked it. abIntense picks
;milk.levelintense over milk.levelnonintense. Console-invoked only - never on the load
;path, so the MiscUtil.PrintConsole calls are safe here.
Function TestMilk(Bool abIntense)
	if playerref == none
		playerref = Game.GetPlayer()
	endif
	if milkenable != 1
		MiscUtil.PrintConsole("SLOVE milk: disabled - set milk.enable = 1 (and install Oninus Lactis NG), then 'SLOVE_Config Reload'.")
		return
	endif
	if LactisQuest == none
		MiscUtil.PrintConsole("SLOVE milk: OninusLactis.esp not loaded / quest 0xD61 missing - install Oninus Lactis NG.")
		return
	endif
	if milkrequirebarechest == 1 && playerref.GetWornForm(0x4) != none
		MiscUtil.PrintConsole("SLOVE milk: blocked by the bare-chest gate (body slot occupied). Unequip the chest piece or set milk.requirebarechest = 0.")
		return
	endif
	;MME fullness gate - mirror Lactate's check so the test reports the same skip a live
	;scene would take (else "forcing squirt" prints while Lactate silently no-ops). Only
	;bites when MME actually manages the player (getMilkMaximum > 0).
	if HasMME()
		float milkMax = MME_Storage.getMilkMaximum(playerref)
		if milkMax > 0.0
			int fullness = Math.Ceiling(MME_Storage.getMilkCurrent(playerref) / milkMax * 100)
			if fullness <= milkmmeminfullness
				MiscUtil.PrintConsole("SLOVE milk: MME fullness " + fullness + " percent, at/below milk.mmeminfullness (" + milkmmeminfullness + " percent) - a live scene would SKIP this squirt. Fill up or lower milk.mmeminfullness.")
				return
			endif
			MiscUtil.PrintConsole("SLOVE milk: MME fullness " + fullness + " percent (above " + milkmmeminfullness + " percent) - the squirt will drain the reserve.")
		else
			MiscUtil.PrintConsole("SLOVE milk: MME present but not managing the player - squirting normally, no drain.")
		endif
	endif
	int lvl = milklevelnonintense
	if abIntense
		lvl = milklevelintense
	endif
	MiscUtil.PrintConsole("SLOVE milk: forcing squirt (intense=" + abIntense + " level=" + lvl + ")")
	Lactate(abIntense)
EndFunction

float function GetDirectorLastLabelTime()
	return LastLabelUpdateTime
endfunction

float function GetDirectorLastPhysicsLabelTime()
	return LastPhysicsLabelTime
endfunction

Function ApplySpells()
	;SLO VE: slim port of AddTrackerToSceneIfApplicable. AudioUtil owns the voices,
	;so we silence SexLab's own moan engine per actor (SuppressSexLabVoice, behind
	;director.suppresssexlabvoice); no SFX/resistance module thread control.
	SuppressSexLabVoice()

	;---------------Applying Voice Spell to Player-------------------
	if VoiceSpell
		if playerref.HasSpell(VoiceSpell)
			playerref.RemoveSpell(VoiceSpell)
		endif
		if enablevoice == 1
			printdebug("playerref added SLO VE Voice Spell")
			playerref.AddSpell(VoiceSpell, abVerbose = False)
		endif
	endif

	;---------------Applying SFX Spell to Actors (all positions, creatures too)------------------
	if enablesfx == 1 && SFXSpell
		int y = 0
		while y < actorList.length
			if actorList[y].HasSpell(SFXSpell)
				actorList[y].RemoveSpell(SFXSpell)
			endif
			printdebug(actorList[y].getdisplayname() + " added SFX Spell")
			actorList[y].AddSpell(SFXSpell, abVerbose = False)
			y += 1
		EndWhile
	endif

	;---------------Applying Expressions Spell to Actors------------------
	if EnableExpressions == 1 && ExpressionsSpell

		int z = 0
		while z < actorList.length
			if sexlab.GetGender(actorList[z]) <= 1 ;not creature
				if actorList[z].HasSpell(ExpressionsSpell)
					actorList[z].RemoveSpell(ExpressionsSpell)
				endif
				if actorList[z] == playerref && enablepcexpression == 1
					printdebug(actorList[z].getdisplayname() + " added Expression Spell")
					actorList[z].AddSpell(ExpressionsSpell, abVerbose = False)
				elseif sexlab.GetGender(actorList[z]) == 0 && enablemalenpcexpression == 1
					printdebug(actorList[z].getdisplayname() + " added Expression Spell")
					actorList[z].AddSpell(ExpressionsSpell, abVerbose = False)
				elseif sexlab.GetGender(actorList[z]) == 1 && enablefemalenpcexpression == 1
					printdebug(actorList[z].getdisplayname() + " added Expression Spell")
					actorList[z].AddSpell(ExpressionsSpell, abVerbose = False)
				endif
			endif
			z += 1
		EndWhile
	EndIf

	;---------------Applying Resistance Spell to Actors (all positions incl. creatures)------------------
	if enableresistance == 1 && ResistanceSpell
		int r = 0
		while r < actorList.length
			bool apply = false
			if actorList[r] == playerref
				apply = resenablepc == 1
			elseif sexlab.GetGender(actorList[r]) == 0
				apply = resenablemalenpc == 1
			elseif sexlab.GetGender(actorList[r]) == 1
				apply = resenablefemalenpc == 1
			else
				apply = resenablecreaturenpc == 1
			endif
			if actorList[r].HasSpell(ResistanceSpell)
				actorList[r].RemoveSpell(ResistanceSpell)
			endif
			if apply
				printdebug(actorList[r].getdisplayname() + " added Resistance Spell")
				actorList[r].AddSpell(ResistanceSpell, abVerbose = False)
			endif
			r += 1
		EndWhile
	EndIf
EndFunction

;--------------------------- NPC-only scene support START ------------------------
;Per-actor module spells (SLOVE_Expressions/SFX/Resistance) tell a PC-scene actor from
;an NPC-scene actor with CurrentThread.HasPlayer() on their OWN thread - no Director
;call needed - so a PC-scene actor keeps the Director's physics-overlaid labels while an
;NPC-scene actor self-computes base labels off its own thread.

;NPC-only scene adoption. Called from DirectorSceneStart for a thread the player is
;NOT in. Gated by director.enablenpcscenes, a distance-to-player check, and the
;concurrency cap. On success it applies the per-actor module spells to the scene's
;actors (they self-terminate with their own thread) and puts the SLOVE_NpcScene
;ambient-voice ability on one anchor actor. No PC voice engine, no milk, no notifications.
Function TryAdoptNpcScene(int tid)
	;An NPC-only scene is a scene start too: re-read the cached settings, or the
	;gates below and the module switches ApplyModuleSpellsToNpcList reads stay as
	;they were at the last game load or player scene, and a change made in the
	;in-game menu (or a hand edit + reload) never reaches NPC-only scenes. Not
	;while a player scene runs: that scene refreshed them when it started, and
	;its update loop is reading them (the refresh writes milkenable twice).
	if !PlayerInScene
		InitializeDirectorConfigs()
	endif
	if enablenpcscenes != 1
		return
	endif
	SexLabThread t = Sexlab.GetThread(tid)
	if !t || t.HasPlayer()
		return
	endif
	Actor[] positions = t.GetPositions()
	if !positions || positions.length == 0 ;NOT "== None": comparing a None array logs a cast error
		return
	endif
	Actor anchor = positions[0]
	if !anchor
		return
	endif
	;already tracking this scene? (its anchor already carries the ambient ability)
	if NpcSceneSpell && anchor.HasSpell(NpcSceneSpell)
		return
	endif
	;distance gate - only scenes the player could plausibly hear/see
	float dist = playerref.GetDistance(anchor)
	if dist > npcscenedistance
		printdebug("NPC scene ignored - too far (" + (dist as int) + " > " + (npcscenedistance as int) + ")")
		return
	endif
	;concurrency cap (prune dead anchors first - self-healing, no scene-end handshake)
	if PruneNpcSceneAnchors() >= maxnpcscenes
		printdebug("NPC scene ignored - at concurrency cap (" + maxnpcscenes + ")")
		return
	endif

	printdebug("Adopting NPC scene tid=" + tid + " actors=" + positions.length + " anchor=" + anchor.GetDisplayName())
	ApplyModuleSpellsToNpcList(positions)
	if NpcSceneSpell
		anchor.AddSpell(NpcSceneSpell, abVerbose = False)
		if !NpcSceneAnchors ;NOT "== None": comparing a None array logs a cast error
			NpcSceneAnchors = PapyrusUtil.ActorArray(0)
		endif
		NpcSceneAnchors = PapyrusUtil.PushActor(NpcSceneAnchors, anchor)
	endif
EndFunction

;Drop anchors whose NPC scene has ended (thread gone or ability lost); returns the
;count still active. Keeps the concurrency cap honest without a scene-end handshake
;(which would not survive save/load anyway).
int Function PruneNpcSceneAnchors()
	if !NpcSceneAnchors ;NOT "== None": comparing a None array logs a cast error
		NpcSceneAnchors = PapyrusUtil.ActorArray(0)
		return 0
	endif
	Actor[] live = PapyrusUtil.ActorArray(0)
	int i = 0
	while i < NpcSceneAnchors.length
		Actor a = NpcSceneAnchors[i]
		if a && NpcSceneSpell && a.HasSpell(NpcSceneSpell) && Sexlab.GetThreadByActor(a)
			live = PapyrusUtil.PushActor(live, a)
		endif
		i += 1
	endwhile
	NpcSceneAnchors = live
	return live.length
EndFunction

;Apply the per-actor module spells (SFX / Expressions / Resistance) to an NPC-only
;scene's actors, honoring the same enable + per-gender NPC gating as ApplySpells
;(minus the PC voice spell, milk, and the PC-only branches - no actor here is the
;player). remove-then-add is idempotent. Each spell resolves its own thread from the
;actor and self-terminates when that thread ends, so the Director does not track teardown.
Function ApplyModuleSpellsToNpcList(Actor[] list)
	;SFX (all positions incl. creatures)
	if enablesfx == 1 && SFXSpell
		int y = 0
		while y < list.length
			if list[y]
				if list[y].HasSpell(SFXSpell)
					list[y].RemoveSpell(SFXSpell)
				endif
				list[y].AddSpell(SFXSpell, abVerbose = False)
			endif
			y += 1
		endwhile
	endif
	;Expressions (non-creatures, per-gender NPC gates)
	if enableExpressions == 1 && ExpressionsSpell
		int z = 0
		while z < list.length
			if list[z] && sexlab.GetGender(list[z]) <= 1
				if list[z].HasSpell(ExpressionsSpell)
					list[z].RemoveSpell(ExpressionsSpell)
				endif
				if sexlab.GetGender(list[z]) == 0 && enablemalenpcexpression == 1
					list[z].AddSpell(ExpressionsSpell, abVerbose = False)
				elseif sexlab.GetGender(list[z]) == 1 && enablefemalenpcexpression == 1
					list[z].AddSpell(ExpressionsSpell, abVerbose = False)
				endif
			endif
			z += 1
		endwhile
	endif
	;Resistance (all positions incl. creatures, per-gender NPC gates)
	if enableresistance == 1 && ResistanceSpell
		int r = 0
		while r < list.length
			if list[r]
				bool apply = false
				if sexlab.GetGender(list[r]) == 0
					apply = resenablemalenpc == 1
				elseif sexlab.GetGender(list[r]) == 1
					apply = resenablefemalenpc == 1
				else
					apply = resenablecreaturenpc == 1
				endif
				if list[r].HasSpell(ResistanceSpell)
					list[r].RemoveSpell(ResistanceSpell)
				endif
				if apply
					list[r].AddSpell(ResistanceSpell, abVerbose = False)
				endif
			endif
			r += 1
		endwhile
	endif
EndFunction
;--------------------------- NPC-only scene support END ------------------------

;SLO VE: force SexLab's own voice silent for every scene actor so AudioUtil is the
;sole voice source (restores Hentairim's sslVoiceSlots wipe). ForceSilent auto-resets
;when SexLab clears the aliases at scene end, so no restore hook is needed. Gated on
;enablevoice too - never leave a scene dead silent when SLO VE voice is off.
Function SuppressSexLabVoice()
	;!Available() = AudioUtil DLL missing -> AudioUtil.Play no-ops, so DON'T silence
	;SexLab too (that would be dead silence). Fail open to SexLab's own moans instead.
	;!actorList, NOT "actorList == none": comparing a None array logs a cast error
	if enablevoice != 1 || suppresssexlabvoice != 1 || CurrentThread == none || !actorList || !SLOVE_Config.Available()
		return
	endif
	int i = 0
	while i < actorList.length
		;an actor another mod has muted here (SLOVE_Mute_*) keeps whatever SexLab voice
		;state that mod gave them - it may have muted us to let SexLab's voice play
		if SLOVE_Utils.MuteLevel(actorList[i], CurrentThreadID) == 0
			CurrentThread.SetActorVoice(actorList[i], "", true) ;abForceSilent -> SexLab plays no moans for this actor
		endif
		i += 1
	endwhile
	printdebug("SexLab voice silenced for " + actorList.length + " scene actor(s)")
EndFunction

Function RegisterThatSceneIsEnding(Bool maleOnlyScene)
	;SLO VE: no-op kept for consumer-port compatibility (original body was already disabled)
EndFunction

;0 = not probed yet, 1 = AudioUtil supports tagged playback, -1 = it predates it
int audioUtilTagAPI

;the running animation's display name, cached at every scene change so the voice
;trace can name it without a registry lookup per line
string CurrentSceneName

Function PlaySound(String theSound, Actor actorMakingSound, Bool waitForCompletion = True, String group = "", String channel = "", String facts = "")
	;theSound is a AudioUtil category name; slot is resolved from the actor by the DLL.
	;blockLipSync per line when a face (SLS ahegao or our own climax face) owns the
	;actor's mouth, so the moan can't flap the jaw over it. Decided per call - there
	;is no standing block in AudioUtil.
	;PlayTagged with empty facts is byte-for-byte AudioUtil.Play, so every line
	;routes through the tagged path unconditionally - no per-variation branch.
	;The facts only engage tagged pools a Variation-D pack actually ships.
	;PlayTagged and its PlayVoiceTagged native arrived in AudioUtil 0.9.17 (API v6).
	;On an older AudioUtil the call cannot bind and EVERY voice line dies with it -
	;a silent engine on an install that is otherwise fine - so probe the version
	;once and fall back to the untagged Play, which is what PlayTagged reduces to
	;with empty facts anyway. Papyrus resolves global calls lazily, so the tagged
	;branch is never touched on an install that cannot supply it.
	;external mute (SLOVE_Mute_*, see SLOVE_Utils): another mod has taken this actor's
	;voice for the stage or the scene. This is the one door every voice line leaves
	;through - the PC engine, its partner and creature ambience, the NPC-scene
	;driver - so the gate is here; SLOVE_Voice.PlaySound also asks, earlier, only to
	;spare its own ducking and waits. The actor's thread is looked up only when a
	;mute is written on them at all; an actor who resolves to no thread any more
	;(-1, the scene's last moments) is judged on the thread the mute was set in.
	if SLOVE_Utils.MuteWritten(actorMakingSound) && SLOVE_Utils.MuteLevel(actorMakingSound, ActorThreadID(actorMakingSound)) > 0
		printdebug("Voice line dropped (muted by '" + SLOVE_Utils.MutedBy(actorMakingSound) + "') : " + theSound)
		return
	endif
	bool mouthOwned = FaceOwnsMouth(actorMakingSound)
	if audioUtilTagAPI == 0
		if AudioUtil.GetAPIVersion() >= 6
			audioUtilTagAPI = 1
		else
			audioUtilTagAPI = -1
			SLOVE_Log.WriteLog("Voice : AudioUtil API v" + AudioUtil.GetAPIVersion() + " predates tagged playback (v6 / 0.9.17) - Variation-D facts ignored, untagged pools play as before", 0)
		endif
	endif
	int h
	if audioUtilTagAPI == 1
		h = AudioUtil.PlayVoiceTagged(actorMakingSound, theSound, facts, 1.0, group, channel, mouthOwned)
	else
		h = AudioUtil.PlayVoice(actorMakingSound, theSound, 1.0, group, channel, mouthOwned)
	endif
	if enableprintdebug == 1
		TraceVoiceLine(theSound, actorMakingSound, group, channel, facts, h)
	endif
	if h > 0 && channel != ""
		SLOVE_Utils.SetLaneHandle(actorMakingSound, channel, h)
	endif
	if waitForCompletion
		AudioUtil.WaitForHandle(h)
	endif
EndFunction

;Resolution trace for the voice log, written AFTER the play so it can state the
;OUTCOME and not just the request. That distinction is the whole point of it:
;the old trace printed `files=` from GetCategoryFileCount, which is a FULL
;resolve - it walks the alias/fallback ladder and the fallback-slot chain - so
;for the thirteen A-name/B-folder mismatches fixed in 0.6.15 it happily reported
;the F0 stock folder's file count and looked healthy while the pack was being
;bypassed entirely. A log of what we ASKED for cannot catch a resolution bug.
;GetHandlePath is ground truth: the exact wav AudioUtil chose, whose path names
;the pack folder it came from. Read right after the play, while the instance is
;alive. `files` survives only on the nothing-played branch, where it still
;separates "the category resolves nowhere" from "it resolves but the line was
;dropped" (scene-end stop, duck, or a busy channel).
Function TraceVoiceLine(String theSound, Actor actorMakingSound, String group, String channel, String facts, Int h)
	string slot = AudioUtil.GetSlotForActor(actorMakingSound)
	string line = "Play '" + theSound + "' actor=" + actorMakingSound.GetDisplayName()
	line = line + " slot=" + slot + " facts=[" + facts + "]"
	line = line + " anim=" + CurrentSceneName + " stage=" + CurrentStageNum
	line = line + " group=" + group + " chan=" + channel
	if h > 0
		line = line + " -> " + AudioUtil.GetHandlePath(h)
	else
		line = line + " -> NOTHING PLAYED (resolved folder holds " + AudioUtil.GetCategoryFileCount(slot, theSound) + " files)"
	endif
	printdebug(line)
	SLOVE_Log.WriteLog("Voice : " + line, 0)
EndFunction

;true while any SLO VE face owns this actor's mouth - the Director's SLS ahegao
;marker OR SLOVE_Expressions' climax-face marker. Either being set means a voice
;line should play without driving the mouth.
bool Function FaceOwnsMouth(Actor a)
	;a marker face (SLS ahegao / our climax face / an equipped tongue) claimed the mouth
	;via the Expressions tick - block this line so a moan can't flap the jaw over it.
	if StorageUtil.GetIntValue(a, "SLOVE_FaceOwnsMouth_SLS", 0) == 1 || StorageUtil.GetIntValue(a, "SLOVE_FaceOwnsMouth_Expr", 0) == 1
		return true
	endif
	;live oral-giver check (race-free): a mouth actively licking must never have its jaw
	;driven by a moan clip. The _Expr marker above is set only once per Expressions tick,
	;so a line firing in the gap between the tongue equip and that tick would otherwise
	;lipsync and zero the mouth at clip-end - closing it over the equipped tongue until
	;the next tick. Deciding it here at play time closes that window (and also covers
	;tongue-less cunnilingus).
	return IsOralGiver(a)
EndFunction

;True while actor a's own mouth is busy performing oral: the CUN oral label (tag- or
;physics-derived), or - P+ only - the live aOral / aLickingShaft giver flags. Used to
;keep a moan line from lipsyncing a licking mouth. Cheap enough for the per-line path.
bool Function IsOralGiver(Actor a)
	;CUN cunnilingus, RIM rimjob, SBJ/FBJ soft/forced blowjob - all occupy the mouth
	;(authored label). Fall through to the live P+ giver flags only when the label
	;doesn't already say so.
	string oral = GetOralLabel(a)
	if oral == "CUN" || oral == "RIM" || oral == "SBJ" || oral == "FBJ"
		return true
	endif
	if !InteractionsLive()
		return false
	endif
	bool[] f = CurrentThread.GetInteractionFlags(a)
	if f.Length < 27
		return false
	endif
	return f[17] || f[15] ;aOral (licking a crotch) / aLickingShaft
EndFunction

;True when the current scene has live contact data this build can read: SexLab P+
;2.19 or newer AND its detector registered for the thread. The version answer comes
;FIRST - GetInteractionFlags / GetPartnerByInteractionType / GetInteractionVelocity
;do not exist on an older P+ (see SLOVE_Utils.HasInteractionAPI; HasInteractions is
;that probe, taken in InitializeDirectorConfigs), so every one of those calls sits
;behind this. False = stay on the authored stage tags.
bool Function InteractionsLive()
	return HasInteractions && CurrentThread != none && CurrentThread.IsInteractionRegistered()
EndFunction

bool function IsMale(actor char)
	return sexlab.GetGender((char)) == 0
endfunction

;---------------------------Stage Control FUNCTIONS (trimmed)------------------------
;SLO VE: dropped - Enable/DisableOrgasm wrappers. They existed only for
;Hentairim's edging system (hold the orgasm during "hype" lines, release it
;later); SLO VE never disables orgasm, so the enables were re-enabling nothing.

Bool Function AllFemale()

	if sexlab.CountFemale(actorlist) == actorlist.length
		return true
	else
		return false
	endIf
endfunction

function printdebug(string contents = "")
	if enableprintdebug == 1
		SLOVE_Log.WriteLog("SLO VE Director : "+ contents, 0)
	endif
endfunction

;---------------------------Label Engine START------------------------
string[] Stimulationlabelarr
string[] PenisActionLabelarr
string[] OralLabelarr
string[] PenetrationLabelarr
string[] EndingLabelarr
string Labelsconcat
Function UpdateLabelsArr(string anim , int stage)

	Stimulationlabelarr = SLOVE_Hentairim_Tags.GetStimulationlabelarr(anim , stage , actorlist)
	PenisActionLabelarr  = SLOVE_Hentairim_Tags.GetPenisActionLabelarr(anim , stage , actorlist)
	OralLabelarr  = SLOVE_Hentairim_Tags.GetOralLabelarr(anim , stage , actorlist)
	PenetrationLabelarr = SLOVE_Hentairim_Tags.GetPenetrationLabelarr(anim , stage , actorlist)
	EndingLabelarr  =SLOVE_Hentairim_Tags.GetEndingLabelarr(anim , stage , actorlist)

	ApplyClimaxAnnotations(anim)

	;snapshot the tag-derived labels so the physics overlay can revert when contact ends
	BaseStimulationlabelarr = CopyStringArray(Stimulationlabelarr)
	BasePenisActionLabelarr = CopyStringArray(PenisActionLabelarr)
	BaseOralLabelarr = CopyStringArray(OralLabelarr)
	BasePenetrationLabelarr = CopyStringArray(PenetrationLabelarr)
	;new baseline: forget the overlay's per-position anatomy cache and pending hole sample
	PhysPenis = PapyrusUtil.IntArray(0)
	PhysHoleSeen = PapyrusUtil.StringArray(0)

	ApplyPhysicsLabels()

	Labelsconcat = "1" +Stimulationlabelarr[0] + "1" + PenisActionLabelarr[0] + "1" + OralLabelarr[0] + "1" + PenetrationLabelarr[0] + "1" + EndingLabelarr[0]

	printdebug("Stimulationlabelarr : " + Stimulationlabelarr)
	printdebug("PenisActionLabelarr : " + PenisActionLabelarr)
	printdebug("OralLabelarr : " + OralLabelarr)
	printdebug("PenetrationLabelarr : " + PenetrationLabelarr)
	printdebug("EndingLabelarr : " + EndingLabelarr)
endfunction

Function ApplyClimaxAnnotations(string anim)
	;SLSB climax annotations fill EN labels for stages the Hentairim tags don't cover
	if CurrentStageID == ""
		return
	endif
	int[] climaxers = SexlabRegistry.GetClimaxingActors(anim, CurrentStageID)
	if !climaxers || climaxers.Length == 0
		return
	endif
	int z = 0
	while z < EndingLabelarr.Length
		if EndingLabelarr[z] == "LDI" && climaxers.Find(z) > -1
			EndingLabelarr[z] = "ENI" ;registry doesn't distinguish inside/outside; ENI is the common case
		endif
		z += 1
	endwhile
endfunction

;--------------------------------PHYSICS LABEL BRIDGE START--------------------------------;
;When SLPP node-collision detection is registered for the thread, overlay the tag-derived
;labels with what is physically happening. Tags stay as fallback for anything physics
;cannot see (titfuck, posture nuance like cowgirl, ending inside/outside) and for scenes
;where detection is unavailable. The F/S prefix comes from live contact velocity, so
;intensity tracks the real animation speed including user AnimSpeed overrides.
float[] PhysVelEnvelope
bool[] PhysVelFast
;per-position anatomy cache for the overlay (0 unknown, 1 has a penis, -1 none) and
;the last CONTRADICTING hole sample for its two-pass debounce; both reset per stage
int[] PhysPenis
string[] PhysHoleSeen
;tag-derived baselines, snapshotted per stage in UpdateLabelsArr; the overlay always
;derives from these so labels revert when contact ends and posture info survives
string[] BaseStimulationlabelarr
string[] BasePenisActionLabelarr
string[] BaseOralLabelarr
string[] BasePenetrationLabelarr

string[] Function CopyStringArray(string[] src)
	string[] dst = PapyrusUtil.StringArray(src.Length)
	int i = 0
	while i < src.Length
		dst[i] = src[i]
		i += 1
	endwhile
	return dst
EndFunction

Bool Function ApplyPhysicsLabels()
	if usephysicslabels != 1 || !InteractionsLive()
		return false
	endif
	if BasePenetrationLabelarr.Length != actorlist.Length || PenetrationLabelarr.Length != actorlist.Length
		return false
	endif
	if PhysVelEnvelope.Length != actorlist.Length || PhysVelFast.Length != actorlist.Length
		PhysVelEnvelope = PapyrusUtil.FloatArray(actorlist.Length)
		PhysVelFast = PapyrusUtil.BoolArray(actorlist.Length)
	endif
	if PhysPenis.Length != actorlist.Length
		PhysPenis = PapyrusUtil.IntArray(actorlist.Length)
	endif
	if PhysHoleSeen.Length != actorlist.Length
		PhysHoleSeen = PapyrusUtil.StringArray(actorlist.Length)
	endif

	bool changed = false
	int z = 0
	while z < actorlist.Length
		actor pos = actorlist[z]
		if pos != none
			bool recvVag = false
			bool recvAnal = false
			bool recvGrind = false
			bool givesVag = false
			bool givesAnal = false
			bool penisSucked = false
			bool penisDeep = false
			bool penisHJ = false
			bool penisFJ = false
			bool mouthKis = false
			bool mouthDeep = false
			bool mouthOral = false
			bool mouthShaft = false
			actor oralTarget = none
			float maxVel = 0.0

			;one flags call per position; velocity reads only for the types the flags say
			;are active. The indices are SexLab P+ 2.19's InterType order (27 flags) - the
			;28-flag layout of 2.18 and older is gone, and so is support for it.
			bool[] f = CurrentThread.GetInteractionFlags(pos)
			if f.Length >= 27
				recvVag = f[24] ;pVaginal
				recvAnal = f[26] ;pAnal
				recvGrind = f[4] ;pGrinding
				mouthOral = f[17] ;aOral
				mouthDeep = f[19] ;aDeepthroat
				mouthShaft = f[15] ;aLickingShaft
				mouthKis = f[0] ;bKissing
				givesVag = f[23] ;aVaginal
				givesAnal = f[25] ;aAnal
				penisSucked = f[18] ;pOral
				penisDeep = f[20] ;pDeepthroat
				penisHJ = f[10] ;pHandJob
				penisFJ = f[8] ;pFootJob

				;P+ raises these for a GENITAL, not a penis (its pOral reads "position's
				;genital is licked/sucked", pHandJob/pFootJob "genital is stimulated by
				;partner's hands/feet"), so a licked or fingered woman carries them too. On
				;a position without a penis they can only mean oral/fingering received - the
				;licker's own oral label already says CUN - so they must not become a
				;blowjob/handjob/footjob label: that read a licked woman as "her penis is
				;being sucked", dispatched blowjob categories and tagged her "rcv strapon
				;oral". Anatomy is asked once per position per stage (HasPenis costs
				;externals) and only when a flag is up.
				if penisSucked || penisDeep || penisHJ || penisFJ
					if PhysPenis[z] == 0
						if HasPenis(pos)
							PhysPenis[z] = 1
						else
							PhysPenis[z] = -1
						endif
					endif
					if PhysPenis[z] == -1
						penisSucked = false
						penisDeep = false
						penisHJ = false
						penisFJ = false
					endif
				endif

				;2.19 keys both lookups by the position's OWN flag, so there is no
				;giver/receiver argument order left to get wrong, and a none partner asks
				;for the fastest contact of that type across every partner - which is the
				;maximum this loop was building pair by pair anyway. Only the oral target
				;is still resolved by name: its sex decides CUN below.
				if recvVag
					maxVel = MaxAbsVelocity(maxVel, CurrentThread.GetInteractionVelocity(pos, none, 24))
				endif
				if recvAnal
					maxVel = MaxAbsVelocity(maxVel, CurrentThread.GetInteractionVelocity(pos, none, 26))
				endif
				if recvGrind
					maxVel = MaxAbsVelocity(maxVel, CurrentThread.GetInteractionVelocity(pos, none, 4))
				endif
				if mouthOral
					oralTarget = CurrentThread.GetPartnerByInteractionType(pos, 17) ;whom pos licks/sucks
					maxVel = MaxAbsVelocity(maxVel, CurrentThread.GetInteractionVelocity(pos, oralTarget, 17))
				endif
				if givesVag
					maxVel = MaxAbsVelocity(maxVel, CurrentThread.GetInteractionVelocity(pos, none, 23))
				endif
				if givesAnal
					maxVel = MaxAbsVelocity(maxVel, CurrentThread.GetInteractionVelocity(pos, none, 25))
				endif
				if penisSucked
					maxVel = MaxAbsVelocity(maxVel, CurrentThread.GetInteractionVelocity(pos, none, 18))
				endif
				if penisHJ
					maxVel = MaxAbsVelocity(maxVel, CurrentThread.GetInteractionVelocity(pos, none, 10))
				endif
			endif

			;speed envelope: P+ 2.19 hands back a non-negative speed already smoothed
			;over ~0.25s, so one sample no longer lands on a thrust reversal as a bare
			;zero - but it still dips there, and a detection dropout reads 0. Decay the
			;previous peak instead of trusting the instantaneous value.
			float env = PhysVelEnvelope[z] * 0.7
			if maxVel > env
				env = maxVel
			endif
			PhysVelEnvelope[z] = env
			;the numbers physicsfastvelocity is calibrated against
			if enableprintdebug == 1 && env > 0.0
				printdebug("Physics speed - pos " + z + ": sample " + maxVel + ", envelope " + env + ", fast at " + physicsfastvelocity)
			endif
			;hysteresis: rise to F at the threshold, fall back to S only well below it,
			;so a sub-second thrust cycle sampled at 0.5s does not flap the prefix
			if !PhysVelFast[z] && env >= physicsfastvelocity
				PhysVelFast[z] = true
			elseif PhysVelFast[z] && env < physicsfastvelocity * physicsslowfactor
				PhysVelFast[z] = false
			endif
			string sp = "S"
			if PhysVelFast[z]
				sp = "F"
			endif

			;each label derives from the immutable tag baseline: overlays apply on top,
			;and when contact ends newlbl falls back to the baseline, reverting the array

			;Penetration label (receiver view)
			string base = BasePenetrationLabelarr[z]
			string newlbl = base
			;the measured hole as a code - V / A / D, "" = no contact
			string hole = ""
			if recvVag && recvAnal
				hole = "D"
			elseif recvVag
				hole = "V"
			elseif recvAnal
				hole = "A"
			endif
			;the tag's hole, same codes ("" = the tags have no penetration here)
			string baseHole = ""
			if base == "SVP" || base == "FVP" || base == "SCG" || base == "FCG"
				baseHole = "V"
			elseif base == "SAP" || base == "FAP" || base == "SAC" || base == "FAC"
				baseHole = "A"
			elseif base == "SDP" || base == "FDP"
				baseHole = "D"
			endif
			;debounce a measured hole that CONTRADICTS a tagged one: the two openings sit
			;close (seen with P+ 2.18's node detector; kept for 2.19's surface detector
			;until proven unnecessary), so a single pVaginal sample on an anal-tagged
			;stage used to flip the label to VP for one pass (the category said vaginal
			;while the facts and PPA said anal). Velocity has a hysteresis for the same
			;reason; the hole gets a two-pass confirmation - the same reading on two
			;consecutive passes before it overrides the tag. A hole that agrees with the
			;tag, a tag without penetration or a DP tag apply at once, as before; contact
			;ending reverts at once too.
			if hole != "" && baseHole != "" && baseHole != "D" && hole != baseHole
				if PhysHoleSeen[z] != hole
					PhysHoleSeen[z] = hole ;first contradicting sample: hold the current label
					newlbl = PenetrationLabelarr[z]
					hole = "?"
				endif
			else
				PhysHoleSeen[z] = ""
			endif
			if hole == "D"
				newlbl = sp + "DP"
			elseif hole == "V"
				if base == "SCG" || base == "FCG"
					newlbl = sp + "CG" ;keep cowgirl posture from tags
				else
					newlbl = sp + "VP"
				endif
			elseif hole == "A"
				if base == "SAC" || base == "FAC"
					newlbl = sp + "AC"
				else
					newlbl = sp + "AP"
				endif
			endif
			if newlbl != PenetrationLabelarr[z]
				PenetrationLabelarr[z] = newlbl
				changed = true
			endif

			;Penis action label (giver view)
			base = BasePenisActionLabelarr[z]
			newlbl = base
			if givesVag
				newlbl = sp + "DV"
			elseif givesAnal
				newlbl = sp + "DA"
			elseif penisDeep
				newlbl = "FMF"
			elseif penisSucked
				newlbl = sp + "MF"
			elseif penisHJ
				newlbl = sp + "HJ"
			elseif penisFJ
				newlbl = sp + "FJ"
			endif
			if newlbl != PenisActionLabelarr[z]
				PenisActionLabelarr[z] = newlbl
				changed = true
			endif

			;Oral label (mouth view) - same priority order as the tag version
			base = BaseOralLabelarr[z]
			newlbl = base
			if base == "RIM"
				;authored rim lick: the collision flags know crotches, not anuses, so no
				;physics reading can refine RIM - never let a stray kiss/oral flag mask it
			elseif mouthKis
				newlbl = "KIS"
			elseif mouthDeep
				newlbl = "FBJ"
			elseif mouthOral
				if oralTarget != none && Sexlab.GetGender(oralTarget) % 2 == 1
					newlbl = "CUN"
				elseif sp == "F"
					newlbl = "FBJ"
				else
					newlbl = "SBJ"
				endif
			elseif mouthShaft
				newlbl = "SBJ"
			endif
			if newlbl != OralLabelarr[z]
				OralLabelarr[z] = newlbl
				changed = true
			endif

			;Stimulation label - grinding is the only physical signal for it
			base = BaseStimulationlabelarr[z]
			newlbl = base
			if recvGrind && base != "BST"
				newlbl = sp + "ST"
			endif
			if newlbl != Stimulationlabelarr[z]
				Stimulationlabelarr[z] = newlbl
				changed = true
			endif
		endif
		z += 1
	endwhile

	if changed
		Labelsconcat = "1" +Stimulationlabelarr[0] + "1" + PenisActionLabelarr[0] + "1" + OralLabelarr[0] + "1" + PenetrationLabelarr[0] + "1" + EndingLabelarr[0]
		printdebug("Physics labels applied - Stim: " + Stimulationlabelarr + " PenisAction: " + PenisActionLabelarr + " Oral: " + OralLabelarr + " Penetration: " + PenetrationLabelarr)
	endif
	return changed
EndFunction

float Function MaxAbsVelocity(float current, float candidate)
	float a = Math.abs(candidate)
	if a > current
		return a
	endif
	return current
EndFunction
;--------------------------------PHYSICS LABEL BRIDGE END--------------------------------;

bool Function SceneisIntense()
	return stringutil.find(Labelsconcat ,"1F") > -1
endfunction

;----------------LABEL GETTERS===============
string function GetStimulationlabel(actor char)
	if !CurrentThread
		return ""
	endif
	int idx = CurrentThread.GetPositionIdx(char)
	if idx < 0
		return ""
	endif
	return Stimulationlabelarr[idx]
endfunction

string function GetPenisActionLabel(actor char)
	if !CurrentThread
		return ""
	endif
	int idx = CurrentThread.GetPositionIdx(char)
	if idx < 0
		return ""
	endif
	return PenisActionLabelarr[idx]
endfunction

string function GetOralLabel(actor char)
	if !CurrentThread
		return ""
	endif
	int idx = CurrentThread.GetPositionIdx(char)
	if idx < 0
		return ""
	endif
	return OralLabelarr[idx]
endfunction

string function GetPenetrationLabel(actor char)
	if !CurrentThread
		return ""
	endif
	int idx = CurrentThread.GetPositionIdx(char)
	if idx < 0
		return ""
	endif
	return PenetrationLabelarr[idx]
endfunction

string function GetEndingLabel(actor char)
	if !CurrentThread
		return ""
	endif
	int idx = CurrentThread.GetPositionIdx(char)
	if idx < 0
		return ""
	endif
	return EndingLabelarr[idx]
endfunction

Bool Function ActorIsgettingTitfucked(actor char)
	return  Getpenisactionlabel(char) == "STF" || Getpenisactionlabel(char) == "FTF"
endfunction

Bool Function ActorIsgivingtitfuck(actor char)
	if actorlist[0] != char || actorlist.length < 2
		return false
	endif
	if Getpenisactionlabel(actorlist[1]) == "STF" || Getpenisactionlabel(actorlist[1]) == "FTF"
		return true
	endif
	;third position tested only when present (out-of-bounds guard); STF was a copy-paste of FTF before
	if actorlist.length > 2 && (Getpenisactionlabel(actorlist[2]) == "STF" || Getpenisactionlabel(actorlist[2]) == "FTF")
		return true
	endif
	return false
endfunction

Bool Function ActorIsgettingHandjobbed(actor char)
	return  Getpenisactionlabel(char) == "SHJ" || Getpenisactionlabel(char) == "FHJ"
endfunction

Bool Function ActorIsgettingFootjobbed(actor char)
	return  Getpenisactionlabel(char) == "SFJ" || Getpenisactionlabel(char) == "FFJ"
endfunction

Bool Function ActorIsgettingSuckedOff(actor char)
	return  Getpenisactionlabel(char) == "SMF" || Getpenisactionlabel(char) == "FMF"
endfunction

Bool Function IsgettingPenetrated(actor char)
	return IsGettingAnallyPenetrated(char) || IsGettingVaginallyPenetrated(char)
endfunction

Bool Function IsgettingDoublePenetrated(actor char)
	return GetPenetrationLabel(char) == "SDP" || GetPenetrationLabel(char) == "FDP"
endfunction

Bool Function IsLeadIN(actor char)
	return GetStimulationlabel(char) == "LDI" && GetPenisActionlabel(char) == "LDI" && GetPenetrationlabel(char) == "LDI" && GetOralLabel(char) == "LDI" && GetEndingLabel(char) == "LDI"
endfunction

Bool Function IsSuckingoffOther(actor char)
	return GetOralLabel(char) == "SBJ" ||  GetOralLabel(char) == "FBJ"
endfunction

Bool Function IsCowgirl(actor char)
	return GetPenetrationLabel(char) == "SCG" ||  GetPenetrationLabel(char) == "FCG" ||  GetPenetrationLabel(char) == "SAC" ||  GetPenetrationLabel(char) == "FAC"
endfunction

Bool Function IsEnding(actor char)
	return GetEndingLabel( char) == "ENI" || GetEndingLabel( char) == "ENO"
endfunction

Bool Function IsGettingVaginallyPenetrated(actor char)
	return GetPenetrationLabel(char) == "SVP" || GetPenetrationLabel(char) == "FVP" || GetPenetrationLabel(char) == "SCG" || GetPenetrationLabel(char) == "FCG" || GetPenetrationLabel(char) == "SDP" || GetPenetrationLabel(char) == "FDP"
endfunction

Bool Function IsGettingAnallyPenetrated(actor char)
	return GetPenetrationLabel(char) == "SAP" || GetPenetrationLabel(char) == "FAP"  || GetPenetrationLabel(char) == "SAC" || GetPenetrationLabel(char) == "FAC" || GetPenetrationLabel(char) == "SDP" || GetPenetrationLabel(char) == "FDP"
endfunction

Bool Function IsGivingAnalPenetration(actor char)
	return GetPenisActionLabel(char) == "FDA" || GetPenisActionLabel(char) == "SDA"
endfunction

Bool Function IsGivingVaginalPenetration(actor char)
	return GetPenisActionLabel(char) =="FDV" || GetPenisActionLabel(char) == "SDV"
endfunction
;---------------------------Label Engine END------------------------

;---------------------------Director's Utility START------------------------

int Function GetLegacyStageNum(String asScene, String asStage)


	string[] all_stages = SexlabRegistry.GetAllStages(asScene)

	if SexlabRegistry.StageExists(asScene, asStage)
		int stage_num = all_stages.find(asStage) + 1
		return stage_num
	else

		return 0
	endif
EndFunction

int Function GetLegacyStagesCount(String asScene)
	int stages_count = SexlabRegistry.GetAllStages(asScene).Length
	return stages_count
EndFunction

bool Function isFinalStage()

	return CurrentStageNum >= GetFinalStageNum()
EndFunction

int Function GetFinalStageNum()
	;SLO VE: custom-scene branch dropped

	string[] AllStages = SexlabRegistry.GetAllStages(currentsceneid)

	;look for ending

	Bool Foundending
	int FinalStageNum = AllStages.length
	int z = AllStages.length
	while z > 0 && !Foundending
		string tmpendinglabel = SLOVE_Hentairim_Tags.EndingLabel(CurrentSceneid , z , 0)
		if tmpendinglabel == "ENO" || tmpendinglabel == "ENI"
			Foundending = true
			FinalStageNum = z
		endif
		z -= 1
	endwhile

	if !Foundending
		;no EN tags - fall back to SLSB climax annotations from the registry.
		;GetClimaxStages' documented all-positions sentinel (n = -1) is validated as a
		;position index by the P+ native BEFORE the sentinel is honored, so it logs an
		;"Invalid position idx" error on every call - ask per position and union the
		;lists instead (same set, no log spam)
		int posCount = SexlabRegistry.GetActorCount(currentsceneid)
		string[] climaxstages
		int maxidx = -1
		int idx = -1
		int c = 0
		int pos = 0
		while pos < posCount
			climaxstages = SexlabRegistry.GetClimaxStages(currentsceneid, pos)
			if climaxstages
				c = 0
				while c < climaxstages.Length
					idx = AllStages.Find(climaxstages[c])
					if idx > maxidx
						maxidx = idx
					endif
					c += 1
				endwhile
			endif
			pos += 1
		endwhile
		if maxidx > -1
			FinalStageNum = maxidx + 1
		endif
	endif

	return FinalStageNum
EndFunction

bool Function isAlmostFinalStage()

	return CurrentStageNum >= GetFinalStageNum() - 1
EndFunction

bool Function PCisVictim()
	return CurrentThread.GetSubmissive(playerref)
EndFunction

bool Function isVictim(actor char)
	return CurrentThread.GetSubmissive(char)
EndFunction

bool Function PCisAggressor()
	actor[] victimlist = CurrentThread.GetSubmissives()
	int z = 0
	while z < victimlist.length
		if victimlist[z] == playerref
			return false
		endif
		z += 1
	endwhile

	if victimlist.length > 0
		return true
	else
		return  false
	endif
EndFunction

Bool Function ScenehasCreatures()
	return sexlab.CountCreatures(actorList) > 0
endfunction

Bool function IshugePP(actor char)
	int HugePPSchlongSize
	HugePPSchlongSize = SLOVE_Config.GetInt("director.soshugeppsize" ,6)
	Race charRace = char.GetRace()
	String charraceName = charRace.GetName()
	if stringutil.find(charraceName, "Brute") > -1 || stringutil.find(charraceName, "Spider") > -1 || stringutil.find(charraceName, "Lurker") > -1 || stringutil.find(charraceName, "Daedroth") > -1 || stringutil.find(charraceName, "Horse") > -1 || stringutil.find(charraceName, "Bear") > -1 || stringutil.find(charraceName, "Chaurus") > -1 || stringutil.find(charraceName, "Dragon") > -1 || charraceName == "Frost Atronach" || stringutil.find(charraceName, "Giant") > -1 || charraceName == "Mammoth" || charraceName == "Sabre Cat" || stringutil.find(charraceName, "Troll") > -1 || charraceName == "Werewolf" || stringutil.find(charraceName, "Gargoyle") > -1 || charraceName == "Dwarven Centurion" || stringutil.find(charraceName, "Ogre") > -1 || charraceName == "Ogrim" || charraceName == "Nest Ant Flier"
		return True
	else
		;if Schlong is big
		if (SchlongFaction)
			return char.GetFactionRank(SchlongFaction) >= HugePPSchlongSize
		elseif TNG_Gentlewoman
			if char.GetActorBase().GetSex() == 1 && char.HasKeyword(TNG_Gentlewoman) && TNG_PapyrusUtil.GetActorSize(char) == 4
				return true
			else
				return false
			endif
		elseif PO3_SKSEFunctions.IsPluginFound("TheNewGentleman.esp") && TNG_PapyrusUtil.GetActorSize(char) == 4
			return true
		endif
		return false
	endif
EndFunction

Int Function GetNormalizedPenisSize(Actor char)
	;0-4 scale (4 = huge); -1 = female / no sizing mod. Ported from
	;IVDTControllerScript for the SFX module's ejaculation-sound pick.
	int ModPenisSize = -1
	int HugePPSchlongSize = SLOVE_Config.GetInt("director.soshugeppsize", 6)

	Int Sex = Sexlab.GetSex(char)

	if Sex == 1
		return -1
	endif

	if Sex >= 3 ; creature
		if IshugePP(char)
			return 4
		elseif IsSmallPP(Char)
			return 0
		else
			return 2
		endif
	else
		if SchlongFaction
			int SchlongSize = char.GetFactionRank(SchlongFaction) ; 1 - 16
			if SchlongSize < 1
				SchlongSize = 1
			elseif SchlongSize > 16
				SchlongSize = 16
			endif

			if SchlongSize >= HugePPSchlongSize
				ModPenisSize = 4
			else
				; Scale 0 -> 3 for ranks below threshold
				ModPenisSize = Math.Floor((SchlongSize * 3.0) / HugePPSchlongSize)
			endif

		elseif PO3_SKSEFunctions.IsPluginFound("TheNewGentleman.esp")
			ModPenisSize = TNG_PapyrusUtil.GetActorSize(char)
		endif
	endif

	return ModPenisSize
EndFunction

Bool Function IsSmallPP(Actor Char)
	Int Sex = Sexlab.GetSex(char)
	if Sex <= 2
		return GetNormalizedPenisSize(Char) <= 0
	else
		String charraceName = char.GetRace().GetName()
		if stringutil.find(charraceName, "rabbit") > -1 || stringutil.find(charraceName, "fox") > -1 || stringutil.find(charraceName, "Skeever") > -1
			return TRUE
		else
			return false
		endIf
	endif

EndFunction

;-----------Schlong alignment memory (SLOVE_SFX adaptive velocity)-----------
;The SFX module's SOSBend calibration search records the bend that produced
;SLPP collision data, keyed per scene|stage|position; the director reapplies
;it on every stage change so the search doesn't repeat.

Function SaveSchlongAdjustment(int schlongposition, int value)
	string sceneName = SexlabRegistry.GetSceneName(CurrentSceneID)
	string strkey = sceneName + "|" + CurrentStageNum + "|" + schlongposition
	printdebug("SaveSchlongAdjustment: " + strkey + " = " + value)
	jsonutil.SetIntValue("SLOVE/SchlongAdjustment.json", strkey, value)
endFunction

Function LoadSchlongAdjustment()
	int z
	string sceneName = SexlabRegistry.GetSceneName(CurrentSceneID)

	while z < actorList.Length
		Int Adjustment = jsonutil.GetIntValue("SLOVE/SchlongAdjustment.json", sceneName + "|" + CurrentStageNum + "|" + z, 0)
		if Adjustment != 0
			Debug.SendAnimationEvent(actorList[z], "SOSBend" + Adjustment as string)
			printdebug("LoadSchlongAdjustment: position " + z + " -> SOSBend" + Adjustment)
		endIf
		z += 1
	endwhile
endFunction

Bool Function IsWearingGag(Actor char)
	if !zad_DeviousGag ;SLO VE: Devious Devices not installed
		return false
	endif
	return char.WornHasKeyword(zad_DeviousGag)
endfunction

;---------------------------Director's Utility END------------------------

;---------------------------Scene API pass-throughs START------------------------
;SLO VE: thin wrappers so consumers never touch SexLabThread directly; this plus the
;SLOVE_* mod events is the whole framework seam (see docs\framework-adapter.md)

Actor[] Function GetPositions()
	if !CurrentThread
		Actor[] emptylist
		return emptylist
	endif
	return CurrentThread.GetPositions()
EndFunction

int Function GetPositionIdx(actor char)
	if !CurrentThread
		return -1
	endif
	return CurrentThread.GetPositionIdx(char)
EndFunction

int Function GetEnjoyment(actor char)
	if !CurrentThread
		return 0
	endif
	return CurrentThread.GetEnjoyment(char)
EndFunction

float Function GetTimeTotal()
	if !CurrentThread
		return 0.0
	endif
	return CurrentThread.GetTimeTotal()
EndFunction

bool Function HasSceneTag(string asTag)
	if !CurrentThread
		return false
	endif
	return CurrentThread.HasSceneTag(asTag)
EndFunction

bool Function IsSubmissive(actor char)
	if !CurrentThread
		return false
	endif
	return CurrentThread.GetSubmissive(char)
EndFunction

;Does this actor have a penis to receive a penis act with: a man, a futa or a male
;creature (SexLab sex tiers 0/2/3), or a female-tier actor SOS or TNG schlongs.
;The physics overlay keys its pOral/pHandJob/pFootJob reading on it - see
;ApplyPhysicsLabels. Costs externals; callers cache per position.
Bool Function HasPenis(Actor char)
	if !char
		return false
	endif
	int tier = GetSexTier(char)
	if tier == 0 || tier == 2 || tier == 3
		return true
	elseif tier != 1
		return false ;female creature
	endif
	if schlongfaction && char.IsInFaction(schlongfaction)
		return true
	endif
	if TNG_Gentlewoman && char.HasKeyword(TNG_Gentlewoman)
		return true
	endif
	return false
EndFunction

;Is SexLab P+ animating this actor with a strap-on (it equipped one for the scene)?
;The voice engine's implement facts ask this instead of guessing "strapon" for any
;woman without a schlong.
Bool Function IsUsingStrapon(Actor char)
	if !CurrentThread || !char
		return false
	endif
	return CurrentThread.IsUsingStrapon(char)
EndFunction

string Function GetActiveSceneId()
	return currentSceneID
EndFunction

int Function GetStageNum()
	return CurrentStageNum
EndFunction

int Function GetStagesCount()
	if currentSceneID == ""
		return 0
	endif
	return GetLegacyStagesCount(currentSceneID)
EndFunction

int Function GetGender(actor char)
	return sexlab.GetGender(char)
EndFunction

;The actor's SEX TIER, where the two frameworks disagree: P+ has a futa tier
;(Male 0 / Female 1 / Futa 2) that classic lacks, and P+'s GetGender reports a
;base-female futa as 1. Consumers asking "is this a plain female" must go
;through here or they misread a futa on P+ (HasSchlong's TNG branch did).
int Function GetSexTier(actor char)
	return sexlab.GetSex(char)
EndFunction

int Function GetThreadID()
	if !CurrentThread
		return -1
	endif
	return CurrentThread.GetThreadID()
EndFunction

;True while the scene on this thread is the player scene this script is running.
;The voice engine asks every cycle. Its other end signals are an AnimationEnd
;with the thread id it read at its start and the 3s AnimationisEnding() window,
;and an engine that missed both - or had read the id of a thread that was not
;its scene - used to talk on after the scene for good
bool Function IsRunningScene(int tid)
	return PlayerInScene && CurrentThread != none && CurrentThreadID == tid
EndFunction

bool Function HasSubmissives()
	if !CurrentThread
		return false
	endif
	return CurrentThread.GetSubmissives().length > 0
EndFunction

;the per-position PenisAction label for the CURRENT scene/stage - what Voice
;reads for actors other than the lead (titfuck/handjob/footjob-others
;detection). Lives here because the SLOVE_Hentairim_Tags signature is
;annotation-scheme-specific (string scene id on P+, sslBaseAnimation on
;classic), which was the last direct label call keeping SLOVE_Voice
;framework-bound.
string Function GetPenisActionLabelAtPos(int position)
	return SLOVE_Hentairim_Tags.PenisActionLabel(currentSceneID, CurrentStageNum, position)
EndFunction

Bool Function PCInSex()
	return PCInSex
EndFunction

;================= CONSOLE DIAGNOSTIC: current-anim dump =====================
;Dumps the live scene's tags, per-actor labels, resolved AudioUtil slot and the
;label-derived voice branch. Each line goes to BOTH the console AND the SLOVE user
;log (SLOVE.0.log) via DumpLine, so it is visible in-game and captured for later
;reading. Reached from SLOVE_Test.DumpAnim (the `slovetest anim` console command) -
;a user-invoked command, NOT the load path (console printing on the thaw CTDs the load).
Function DumpCurrentAnim()
	if !PlayerInScene || CurrentThread == none
		DumpLine("SLO VE: no active scene (player not in a tracked SexLab scene).")
		return
	endif
	DumpLine("=== SLO VE anim dump ===")
	DumpLine("scene " + currentSceneID + "  stage " + CurrentStageNum + "/" + GetStagesCount() + "  intense=" + SceneisIntense() + "  time=" + (GetTimeTotal() as int) + "s")
	DumpLine("tags: " + DebugPresentTags())
	DumpLine("SFX tag: " + DebugSfxLabel(SLOVE_Hentairim_Tags.GetSFX(currentSceneID, CurrentStageNum)))
	Actor[] pos = GetPositions()
	int i = 0
	while i < pos.length
		Actor a = pos[i]
		if a
			string mark = " "
			if a == playerref
				mark = "*"
			endif
			DumpLine(mark + "[" + i + "] " + a.GetDisplayName() + "  sex=" + DebugSexLabel(a) + "  role=" + DebugRoleLabel(a) + "  slot=" + AudioUtil.GetSlotForActor(a) + "  enjoy=" + GetEnjoyment(a))
			DumpLine("     labels: stim=" + GetStimulationlabel(a) + " penis=" + GetPenisActionLabel(a) + " oral=" + GetOralLabel(a) + " pen=" + GetPenetrationLabel(a) + " end=" + GetEndingLabel(a))
			DumpLine("     voice: " + DebugVoiceHint(a))
		endif
		i += 1
	endwhile
	DumpLine("(voice = label-derived branch; runtime also applies gag/orgasm/hype/timing overrides. Use 'slovetest sample <slot> <cat>' to test a folder.)")
EndFunction

;one dump line -> console (immediate, in-game) AND the SLOVE user log (persisted in
;SLOVE.0.log). Only ever called from the user-invoked dump, never the load path.
Function DumpLine(string s)
	MiscUtil.PrintConsole(s)
	SLOVE_Log.WriteLog(s, 0)
EndFunction

string Function DebugSexLabel(actor char)
	int g = GetGender(char)
	if g == 0
		return "M"
	elseif g == 1
		return "F"
	endif
	return "creature"
EndFunction

string Function DebugRoleLabel(actor char)
	if IsSubmissive(char)
		return "victim/receiving"
	endif
	return "-"
EndFunction

;SFX code -> friendly name (mirrors SLOVE_SFX's tag->constant map). "" = no explicit
;SFX tag, so SLOVE_SFX falls back to label-based slush/clap/kissing selection.
string Function DebugSfxLabel(string code)
	if code == "SS"
		return "SS (LightSlushing)"
	elseif code == "MS"
		return "MS (MediumSlushing)"
	elseif code == "FS"
		return "FS (HeavySlushing)"
	elseif code == "RS"
		return "RS (RapidSlushing)"
	elseif code == "SC"
		return "SC (SlowClap)"
	elseif code == "MC"
		return "MC (MediumClap)"
	elseif code == "FC"
		return "FC (FastClap)"
	elseif code == "NA"
		return "NA (explicitly silent)"
	endif
	return "(none - SLOVE_SFX falls back to label-based slush/clap/kissing)"
EndFunction

;one "tag " chip per present scene tag (lowercase - SLSB registries store tags lowercased)
string Function TagChip(string t)
	if HasSceneTag(t)
		return t + " "
	endif
	return ""
EndFunction

string Function DebugPresentTags()
	string r = ""
	r = r + TagChip("aggressive") + TagChip("loving") + TagChip("dirty") + TagChip("lesbian") + TagChip("ff") + TagChip("mf") + TagChip("mm")
	r = r + TagChip("cunnilingus") + TagChip("cun") + TagChip("licking") + TagChip("lick") + TagChip("69") + TagChip("kissing") + TagChip("kiss")
	r = r + TagChip("blowjob") + TagChip("oral") + TagChip("vaginal") + TagChip("anal") + TagChip("cowgirl") + TagChip("doggy") + TagChip("doggystyle")
	r = r + TagChip("standing") + TagChip("kneeling") + TagChip("handjob") + TagChip("footjob") + TagChip("titfuck") + TagChip("boobjob") + TagChip("masturbation")
	r = r + TagChip("faint") + TagChip("sleep") + TagChip("necro") + TagChip("unconscious") + TagChip("creature") + TagChip("forced") + TagChip("rough")
	if r == ""
		return "(none matched the known list)"
	endif
	return r
EndFunction

;Label-derived voice branch for one actor, mirroring the SLOVE_Voice.OnUpdate predicate
;ORDER. Approximate: OnUpdate also has gag/orgasm-hype/timing branches that this cannot
;see from labels alone. [] shows the representative category for that branch where known.
string Function DebugVoiceHint(actor char)
	string oral = GetOralLabel(char)
	string pen = GetPenetrationLabel(char)
	string penis = GetPenisActionLabel(char)
	string stim = GetStimulationlabel(char)
	string ending = GetEndingLabel(char)
	bool intense = SceneisIntense()
	if oral == "KIS"
		return "kissing -> PlayKissing"
	elseif oral == "SBJ" || oral == "FBJ"
		if intense
			return "giving blowjob (intense) -> PlayBlowjob [BlowjobActionIntense]"
		endif
		return "giving blowjob -> PlayBlowjob [BlowjobActionSoft]"
	elseif oral == "RIM"
		return "rimjob -> PlayRimjob [Rimjob]"
	elseif oral == "CUN"
		return "cunnilingus -> PlayCunnilingus (or PlayRimjob in a rim-tagged scene)"
	elseif pen == "SDP" || pen == "FDP"
		return "double penetration -> PlayGettingFuckedDouble"
	elseif pen == "SCG" || pen == "FCG" || pen == "SAC" || pen == "FAC"
		return "cowgirl -> PlayCowgirl"
	elseif pen == "SVP" || pen == "FVP" || pen == "SAP" || pen == "FAP"
		if intense
			return "getting penetrated (intense) -> PlayGettingFucked [NearOrgasmNoises/IntenseAnal]"
		endif
		return "getting penetrated -> PlayGettingFucked [PenetrativeGrunts]"
	elseif penis == "SMF" || penis == "FMF"
		return "getting blowjob (male) -> PlayMaleComments/Moaning"
	elseif penis == "SDV" || penis == "FDV" || penis == "SDA" || penis == "FDA"
		return "penetrating other -> PlayFuckingOthers"
	elseif penis == "STF" || penis == "FTF" || penis == "SHJ" || penis == "FHJ" || penis == "SFJ" || penis == "FFJ"
		return "getting stroked (hj/tf/fj) -> PlayGettingStimulated/StimulatingOthers"
	elseif stim == "SST" || stim == "FST" || stim == "BST"
		return "getting stimulated -> PlayGettingStimulated"
	elseif ending == "ENO" || ending == "ENI"
		return "ending -> PlayEnding"
	elseif oral == "LDI" && pen == "LDI" && penis == "LDI" && stim == "LDI"
		return "lead-in (no action tags yet) -> PlayLeadIn"
	endif
	return "(no primary action matched these labels)"
EndFunction
