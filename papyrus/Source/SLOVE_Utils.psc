Scriptname SLOVE_Utils Hidden
{Stateless helpers shared across the SLO VE scripts - each used to exist as
 per-script copies (seven of the logging shim, five each of the plugin probe
 and the pause check). Global functions cannot hold state, so anything needing
 a per-instance cache or a config knob (printdebug, the hot API probes) stays
 in its script.}

;True when the plugin is in the load order.
;
;Game.GetModByName, NOT PO3's IsPluginFound: this is the dependency-free
;probe, and it handles light plugins fine (it returns the FE container index
;for them, never 255). SLO VE proves it - SLOVE.esp is itself ESL-flagged and
;the Director gates every one of its spells on this exact call. An earlier
;version of this comment claimed GetModByName "silently fails for ESL-flagged
;plugins"; that was wrong, and routing SLSO/SLS detection through PO3 on the
;strength of it added an undocumented hard dependency to paths that never had
;one. 255 and -1 both mean not found across SKSE versions.
Bool Function isDependencyReady(String modname) Global
	int index = Game.GetModByName(modname)
	return index != 255 && index != -1
EndFunction

;Error-level line into the SLOVE user log (SLOVE.0.log)
Function WritetoErrorlogs(string Header = "Not Specified", String contents = "") Global
	SLOVE_Log.WriteLog(Header + " : " + contents, 2)
EndFunction

;=== Localized player text (the menu's language choice) ===
;The menu plugin owns lang\*.json and userConfigs.json; these natives read the
;same table. A key is its English sentence. An older SLOVE.dll has no natives:
;HasLocalization gates them, Tr returns the English key, and TrInt fills the
;{} with its number, so a notification never shows a bare key, a blank or the
;raw "{}" placeholder.
Bool Function HasLocalization() Global
	return SKSE.GetPluginVersion("SLOVE") >= 0x00090030
EndFunction

String Function Tr(String asKey) Global
	if HasLocalization()
		return TrNative(asKey)
	endif
	return asKey
EndFunction

String Function TrNative(String asKey) Global Native

String Function TrInt(String asKey, Int aiValue) Global
	if HasLocalization()
		return TrIntNative(asKey, aiValue)
	endif
	int pos = StringUtil.Find(asKey, "{}")
	if pos < 0
		return asKey
	endif
	;Substring's length 0 means "to the end", so a {} at the start takes no head
	string head = ""
	if pos > 0
		head = StringUtil.Substring(asKey, 0, pos)
	endif
	return head + aiValue + StringUtil.Substring(asKey, pos + 2)
EndFunction

String Function TrIntNative(String asKey, Int aiValue) Global Native

;A pack's variation is a consumer label: "D" (tag-shaped) packs dispatch like
;"B" - AudioUtil's tag scoring keys on facts, not on the label
String Function DispatchVariation(String a_variation) Global
	if a_variation == "D"
		return "B"
	endif
	return a_variation
EndFunction

;The per-actor Variation-B remap: the B folder when the speaker's own slot is a
;B (or D) pack AND that slot resolves the folder, else the A-name, which then
;resolves or falls back as usual. One rule for SLOVE_Voice.PlaySound and for
;the NPC-scene driver, which plays through the Director's plain PlaySound and
;has no remap of its own. "Resolves" is CategoryExists: the whole alias and
;fallback ladder plus the slot's fallback chain, so a B name can also land in a
;stock fallback slot.
String Function VarBCategory(Actor a, String aName, String bFolder) Global
	if bFolder == "" || bFolder == aName
		return aName
	endif
	String slot = AudioUtil.GetSlotForActor(a)
	if slot != "" && DispatchVariation(AudioUtil.GetSlotVariation(slot)) == "B" && AudioUtil.CategoryExists(slot, bFolder)
		return bFolder
	endif
	return aName
EndFunction

;True while a menu has the scene frozen. SKSE Menu Framework and other ImGui
;overlays freeze the game WITHOUT entering menu mode, so the Papyrus VM keeps
;ticking and Utility.IsInMenuMode() sees a running game; AudioUtil reads the
;engine's freeze flag natively (API v7). Older AudioUtil: always false = the
;previous behavior. Stateless (one extra GetAPIVersion native per call versus
;the old per-instance caches - noise at tick cadence, and a probe can never go
;stale across an AudioUtil upgrade again).
Bool Function GamePaused() Global
	return AudioUtil.GetAPIVersion() >= 7 && AudioUtil.IsGamePaused()
EndFunction

;=== SexLab P+ interaction API (2.19+) ===
;True on SexLab P+ 2.19 or newer - the first version with the interaction API
;the physics paths read (GetInteractionFlags, GetPartnerByInteractionType,
;GetInteractionVelocity). 2.19 replaced its contact detector and renamed and
;re-indexed all of it, so on an older P+ those members do not exist.
;
;Papyrus binds a member call when it is DISPATCHED, not when the script loads:
;a 2.19-only call that is never reached costs nothing on P+ 2.17 / 2.18, while
;one that is reached logs "method not found" on every poll. So this probe comes
;first in front of every one of them (each caller's InteractionsLive), and one
;build serves every P+ version - below 2.19 the scene simply stays on its
;authored stage tags.
;
;P+ loads an SKSE plugin called "SexLabUtil" and packs its version as
;major<<24 | minor<<16 | patch<<4 (its own SexLabUtil.GetVersionPack unpacks it
;that way): 0x02130000 is 2.19.0. -1 = no such plugin.
Bool Function HasInteractionAPI() Global
	return SKSE.GetPluginVersion("SexLabUtil") >= 0x02130000
EndFunction

;The installed SexLab P+ keeps a scene's editor annotations apart from its tags,
;behind SexLabRegistry.GetSceneAnnotations: every version up to 2.19.0. The
;registry refactor after 2.19.0 made them ordinary tags, which GetSceneTags
;returns, and dropped that function, so there a call to it logs "static function
;not found" on every label read. Builds with the refactor report 2.19.1
;(0x02130010) or newer, 2.19.1-dev.6 being the first. Not told apart: the one
;build before it (2.19.0-dev.5) has the refactor but still reports 2.19.0, and
;keeps logging until it is updated.
Bool Function HasSceneAnnotations() Global
	int v = SKSE.GetPluginVersion("SexLabUtil")
	return v != -1 && v <= 0x02130000
EndFunction

;A SLOVE.dll with the natives is loaded. Since 0.7.10 the scripts need it on
;every scene (the label engine and the PPA readings are its natives); without
;it labels read lead-in, PPA reads nothing and the log fills with unbound-native
;errors. 0.7.0 to 0.7.9 shipped a menu-only SLOVE.dll, so a version below 0.7.10
;counts as missing. Packed like every CommonLib plugin version:
;major<<24 | minor<<16 | patch<<4, so 0.7.10 is 0x000700A0; -1 = not loaded.
;For the warnings only.
Bool Function HasNatives() Global
	return SKSE.GetPluginVersion("SLOVE") >= 0x000700A0
EndFunction

;The running SexLab P+ version as "major.minor.patch", "" when its plugin is
;missing. For log lines only - gate on HasInteractionAPI.
String Function SexLabPPVersion() Global
	int v = SKSE.GetPluginVersion("SexLabUtil")
	if v == -1
		return ""
	endif
	int major = Math.LogicalAnd(Math.RightShift(v, 24), 0xFF)
	int minor = Math.LogicalAnd(Math.RightShift(v, 16), 0xFF)
	int patch = Math.LogicalAnd(Math.RightShift(v, 4), 0xFFF)
	return major + "." + minor + "." + patch
EndFunction

;=== StorageUtil-backed scene state ===
;The string keys ARE the cross-script contract - these accessors are its one
;spelling (a hand-typed key already leaked once: scene teardown unset
;"Scenario" while everything else read "HentaiScenario", so the value
;survived the scene AND the save).

;"Orgasming" on the actor: her climax window - set by the orgasm state
;machine, polled by the update loop and the wait gates
Bool Function IsOrgasming(Actor a) Global
	return StorageUtil.GetIntValue(a, "Orgasming", 0) == 1
EndFunction

Function SetOrgasming(Actor a, Bool active) Global
	if active
		StorageUtil.SetIntValue(a, "Orgasming", 1)
	else
		StorageUtil.UnsetIntValue(a, "Orgasming")
	endif
EndFunction

;"HandlingMaleOrgasm" on the actor: re-entrancy latch for the partner-orgasm
;reaction thread
Bool Function IsHandlingMaleOrgasm(Actor a) Global
	return StorageUtil.GetIntValue(a, "HandlingMaleOrgasm", 0) != 0
EndFunction

Function SetHandlingMaleOrgasm(Actor a, Bool active) Global
	if active
		StorageUtil.SetIntValue(a, "HandlingMaleOrgasm", 1)
	else
		StorageUtil.UnsetIntValue(a, "HandlingMaleOrgasm")
	endif
EndFunction

;"HentaiScenario" on None: the voices-to-expressions sync - Voice names the
;beat it just voiced, SLOVE_Expressions reads it every pass
Function SetHentaiScenario(String scenario) Global
	StorageUtil.SetStringValue(None, "HentaiScenario", scenario)
EndFunction

String Function GetHentaiScenario() Global
	return StorageUtil.GetStringValue(None, "HentaiScenario", "")
EndFunction

Function ClearHentaiScenario() Global
	StorageUtil.UnsetStringValue(None, "HentaiScenario")
EndFunction

;=== External mute (the SLOVE_Mute_* mod events) ===
;Another mod can take an actor's voice - and optionally their face - away from
;SLO VE for the current stage or for the rest of the scene. The events are sent
;FROM the actor, with the caller's name as the string (docs/authors/integration.md):
;  akActor.SendModEvent("SLOVE_Mute_Stage", "MyMod")      until the next stage starts
;  akActor.SendModEvent("SLOVE_Mute_Scene", "MyMod")      until the scene ends
;  akActor.SendModEvent("SLOVE_Unmute_Stage", "MyMod")    lift either one early
;  akActor.SendModEvent("SLOVE_Unmute_Scene", "MyMod")
;numArg >= 1 also hands over the face.
;
;SLOVE_Director receives the events and writes them down through the functions
;below; this block is the ONLY place the SLOVE_Mute* StorageUtil keys are spelled.
;A mute is never cleared when it runs out. It is stamped with the real time it
;arrived, and MuteLevel judges it on every read against marks the Director keeps
;per SexLab thread:
;  - the thread: a mute set in another thread's scene is stale
;  - scene floor: when the PREVIOUS scene on that thread ended. A mute older than
;    that belongs to an earlier scene - thread ids are reused, and the player's
;    scenes nearly all run on thread 0
;  - stage start: when the latest stage began, the scene's first stage aside (a
;    stage mute sent while the scene is still being set up belongs to stage 1).
;    A stage mute older than that has had its stage - with a grace on BOTH sides
;    of the start
;Nothing sweeps, and nothing reads the framework's own stage state, so there is
;no order in which the muting mod and SLO VE have to hear a StageStart - P+ sends
;it BEFORE it advances the stage, and both mods answer the same event. That is
;what the grace is for. Before the start: a mute re-sent in answer to a
;StageStart counts for the stage it announced even when it lands a moment before
;SLO VE marks that stage. After the start: the outgoing stage's mute stays in
;force for the same few seconds, so there is no gap for a voice line or an
;expression pass to slip through while the re-sent mute is still on its way.
;Nothing flips at scene end either, so an engine tearing its scene down still
;sees the mute (a face that was handed over stays handed over).
;Real time restarts with the game, so none of this means anything after a load:
;the Director calls ClearMutes first thing in Maintenance.

;The grace around a stage start, in seconds. Longer = a stage mute sent just
;before a stage change also covers the next stage, and every stage mute outlasts
;its stage by this much; shorter = under script lag a re-sent mute can lose the
;race and leave a gap.
Float Function MuteGrace() Global
	return 2.0
EndFunction

;True when a mute is written on the actor at all - in force or run out. Two
;natives; the cheap first question for a caller that must look the thread up.
Bool Function MuteWritten(Actor a) Global
	return StorageUtil.GetIntValue(a, "SLOVE_MuteScene", 0) > 0 || StorageUtil.GetIntValue(a, "SLOVE_MuteStage", 0) > 0
EndFunction

;0 = not muted, 1 = voice muted, 2 = voice muted and face handed over.
;aiThread: id of the SexLab thread the asking engine has this actor in. Pass -1
;when the actor resolves to no thread any more (a scene in its last moments - on
;P+ an ending thread no longer answers for its actors): the mute is then judged
;on the thread it was set in, for as long as that thread's scene has not ended.
Int Function MuteLevel(Actor a, Int aiThread) Global
	int sceneLevel = StorageUtil.GetIntValue(a, "SLOVE_MuteScene", 0)
	int stageLevel = StorageUtil.GetIntValue(a, "SLOVE_MuteStage", 0)
	if sceneLevel == 0 && stageLevel == 0
		return 0 ;nearly every call ends here
	endif
	int setOn = StorageUtil.GetIntValue(a, "SLOVE_MuteThread", 0) - 1
	float sceneFloor = StorageUtil.GetFloatValue(None, "SLOVE_MuteFloor" + setOn, 0.0)
	if aiThread < 0
		float ended = StorageUtil.GetFloatValue(None, "SLOVE_MuteSceneEnd" + setOn, 0.0)
		if ended > sceneFloor
			sceneFloor = ended
		endif
	elseif aiThread != setOn
		return 0 ;set in a scene on another thread
	endif
	if sceneLevel > 0 && StorageUtil.GetFloatValue(a, "SLOVE_MuteSceneAt", 0.0) <= sceneFloor
		sceneLevel = 0 ;set in an earlier scene on this thread
	endif
	if stageLevel > 0
		float stageAt = StorageUtil.GetFloatValue(a, "SLOVE_MuteStageAt", 0.0)
		if stageAt <= sceneFloor
			stageLevel = 0 ;set in an earlier scene on this thread
		else
			;over once a later stage has started - grace on both sides of that start
			float stageStart = StorageUtil.GetFloatValue(None, "SLOVE_MuteStageStart" + setOn, 0.0)
			float grace = MuteGrace()
			if stageAt < stageStart - grace && Utility.GetCurrentRealTime() >= stageStart + grace
				stageLevel = 0
			endif
		endif
	endif
	if stageLevel > sceneLevel
		return stageLevel
	endif
	return sceneLevel
EndFunction

;The caller name the latest mute on this actor was sent with ("" = none)
String Function MutedBy(Actor a) Global
	return StorageUtil.GetStringValue(a, "SLOVE_MuteBy", "")
EndFunction

;Write a mute down. abScene: for the scene, else for the stage. aiLevel: 1 = voice,
;2 = voice and face. aiThread: the thread the actor is in a scene on.
Function SetMute(Actor a, Int aiThread, Bool abScene, Int aiLevel, String asCaller) Global
	float now = Utility.GetCurrentRealTime()
	if StorageUtil.GetIntValue(a, "SLOVE_MuteThread", 0) != aiThread + 1
		;whatever is still written on the actor comes from another thread's scene
		StorageUtil.UnsetIntValue(a, "SLOVE_MuteScene")
		StorageUtil.UnsetIntValue(a, "SLOVE_MuteStage")
		StorageUtil.SetIntValue(a, "SLOVE_MuteThread", aiThread + 1)
	endif
	StorageUtil.SetStringValue(a, "SLOVE_MuteBy", asCaller)
	;the time first, the level last: a reader between the two natives must never
	;find a level whose time is not there yet
	if abScene
		StorageUtil.SetFloatValue(a, "SLOVE_MuteSceneAt", now)
		StorageUtil.SetIntValue(a, "SLOVE_MuteScene", aiLevel)
	else
		StorageUtil.SetFloatValue(a, "SLOVE_MuteStageAt", now)
		StorageUtil.SetIntValue(a, "SLOVE_MuteStage", aiLevel)
	endif
	;an index for DescribeMute and MutedCount - nothing that decides a mute reads it
	StorageUtil.FormListAdd(None, "SLOVE_MutedActors", a, false)
EndFunction

;Take a mute back. abScene: the scene mute, else the stage mute.
Function LiftMute(Actor a, Bool abScene) Global
	if abScene
		StorageUtil.UnsetIntValue(a, "SLOVE_MuteScene")
	else
		StorageUtil.UnsetIntValue(a, "SLOVE_MuteStage")
	endif
	if !MuteWritten(a)
		StorageUtil.FormListRemove(None, "SLOVE_MutedActors", a, true)
	endif
	StorageUtil.SetFloatValue(None, "SLOVE_MuteLiftedAt", Utility.GetCurrentRealTime())
EndFunction

;True for a few seconds after a mute was lifted or may just have run out (any
;unmute, and any stage start once a mute has been written this session). A mod
;that mutes an actor here has usually force-silenced SexLab's own voice for them
;as well, and hands THAT back when it is done - with ForceSilence off, which also
;drops the silence SLO VE set at scene start, so SexLab's moans would run under
;ours from then on. Its restore, its unmute and SLO VE's own handlers run in any
;order, so the scene drivers re-assert the silence on every tick this is true.
;The window is twice the stage grace: an outgoing stage mute still reads as in
;force for the first half, and a muted actor is skipped.
Bool Function MuteJustLifted() Global
	float liftedAt = StorageUtil.GetFloatValue(None, "SLOVE_MuteLiftedAt", 0.0)
	return liftedAt > 0.0 && Utility.GetCurrentRealTime() - liftedAt < 2.0 * MuteGrace()
EndFunction

;The per-thread marks MuteLevel judges against. SLOVE_Director sets them from
;SexLab's AnimationStarting / AnimationStart, AnimationEnd and StageStart events,
;for EVERY thread - adopted or not, a mute can be sent in any of them.
;
;Scene start. Both start events call this; the second call finds the scene marked.
Function MarkSceneStart(Int aiThread) Global
	float ended = StorageUtil.GetFloatValue(None, "SLOVE_MuteSceneEnd" + aiThread, 0.0)
	if StorageUtil.GetFloatValue(None, "SLOVE_MuteSceneStart" + aiThread, 0.0) > ended
		return
	endif
	;the scene starting now is judged against the end of the one before it. The
	;floor stays put until the NEXT scene starts, so this scene's own end does not
	;turn its mutes off under the engines still tearing it down
	StorageUtil.SetFloatValue(None, "SLOVE_MuteFloor" + aiThread, ended)
	StorageUtil.SetFloatValue(None, "SLOVE_MuteSceneStart" + aiThread, Utility.GetCurrentRealTime())
EndFunction

Function MarkSceneEnd(Int aiThread) Global
	StorageUtil.SetFloatValue(None, "SLOVE_MuteSceneEnd" + aiThread, Utility.GetCurrentRealTime())
EndFunction

Function MarkStageStart(Int aiThread) Global
	float now = Utility.GetCurrentRealTime()
	if StorageUtil.GetFloatValue(None, "SLOVE_MuteFirstStage" + aiThread, 0.0) <= StorageUtil.GetFloatValue(None, "SLOVE_MuteSceneStart" + aiThread, 0.0)
		;the scene's first stage start is not a boundary: stage 1 owns every stage
		;mute sent since the scene was set up (classic sends AnimationStart seconds
		;before the first StageStart, so a mute answering it would be gone at once)
		StorageUtil.SetFloatValue(None, "SLOVE_MuteFirstStage" + aiThread, now)
	else
		StorageUtil.SetFloatValue(None, "SLOVE_MuteStageStart" + aiThread, now)
	endif
	if MutedCount() > 0
		;a stage mute may be running out right here - see MuteJustLifted
		StorageUtil.SetFloatValue(None, "SLOVE_MuteLiftedAt", now)
	endif
EndFunction

;Forget every mute and every mark - one bulk clear of the SLOVE_Mute prefix, on
;all actors and on the None form the per-thread marks live on. Returns how many
;values went. SLOVE_Director calls it first thing on every game load.
Int Function ClearMutes() Global
	return StorageUtil.ClearAllPrefix("SLOVE_Mute")
EndFunction

;How many actors have a mute written on them (see DescribeMute)
Int Function MutedCount() Global
	return StorageUtil.FormListCount(None, "SLOVE_MutedActors")
EndFunction

;Entry aiIndex of that list as one line of text, "" for an actor that is gone.
;The stage / scene numbers are what is WRITTEN; "in force" is MuteLevel's verdict
;on the thread it was set in (a mute that has run out stays written until it is
;lifted or the game is loaded).
String Function DescribeMute(Int aiIndex) Global
	Actor a = StorageUtil.FormListGet(None, "SLOVE_MutedActors", aiIndex) as Actor
	if a == None
		return ""
	endif
	int setOn = StorageUtil.GetIntValue(a, "SLOVE_MuteThread", 0) - 1
	string line = a.GetDisplayName() + " stage=" + StorageUtil.GetIntValue(a, "SLOVE_MuteStage", 0) + " scene=" + StorageUtil.GetIntValue(a, "SLOVE_MuteScene", 0)
	return line + " (1 = voice, 2 = voice + face) by '" + MutedBy(a) + "' on thread " + setOn + ", in force: " + MuteLevel(a, -1)
EndFunction

;=== Break and recover (the SLOVE_Break / SLOVE_Recover mod events) ===
;Public API for other mods (docs/authors/integration.md). Both events are sent
;FROM the actor, so a listener gets the actor as the sender; SLOVE_Break carries
;the game hours the break lasts as its number. They go out on the change only:
;an actor who is already broken does not break again.
;
;A break ends when its hours have passed since the actor's last scene
;(SLOVE_LastSexTime + SLOVE_BrokenPoints hours). SLOVE_Resistance used to notice
;that only when the actor's next scene started; SweepBroken ends it on time,
;from a game-time update SLOVE_Director keeps, so SLOVE_Recover means "now" and
;the StorageUtil keys read recovered from that moment on. This block is the only
;place the two event names and the SLOVE_BrokenActors index are spelled.

;Break the actor for aiHours game hours. Sends SLOVE_Break when they were not
;broken already, and returns whether they were not.
Bool Function MarkBroken(Actor a, Int aiHours) Global
	if a == None || aiHours <= 0
		return false
	endif
	bool fresh = StorageUtil.GetIntValue(a, "SLOVE_BrokenPoints", 0) <= 0
	StorageUtil.SetIntValue(a, "SLOVE_BrokenPoints", aiHours)
	StorageUtil.FormListAdd(None, "SLOVE_BrokenActors", a, false)
	if fresh
		a.SendModEvent("SLOVE_Break", "", aiHours as float)
	endif
	return fresh
EndFunction

;End the actor's break and put their willpower back to 100. Sends SLOVE_Recover
;when they were broken, and returns whether they were.
Bool Function MarkRecovered(Actor a) Global
	if a == None
		return false
	endif
	StorageUtil.FormListRemove(None, "SLOVE_BrokenActors", a, true)
	if StorageUtil.GetIntValue(a, "SLOVE_BrokenPoints", 0) <= 0
		return false
	endif
	;the state first, the event last: a listener finds the keys recovered
	StorageUtil.SetIntValue(a, "SLOVE_Resistance", 100)
	;taken in one native: two sweeps running at once (a game load beside the
	;timer) both get this far, and only one of them may send the event
	if StorageUtil.PluckIntValue(a, "SLOVE_BrokenPoints", 0) <= 0
		return false
	endif
	a.SendModEvent("SLOVE_Recover")
	return true
EndFunction

;Put a broken actor on the list SweepBroken walks. For breaks that were not set
;through MarkBroken: the ones a save from before 0.7.3 carries.
Function IndexBroken(Actor a) Global
	if a && StorageUtil.GetIntValue(a, "SLOVE_BrokenPoints", 0) > 0
		StorageUtil.FormListAdd(None, "SLOVE_BrokenActors", a, false)
	endif
EndFunction

;End every break whose hours have passed (SLOVE_Recover goes out for each) and
;return the game hours until the next one runs out, -1.0 when nobody is broken.
;An actor in a scene is never due: SLOVE_Resistance keeps their time stamp
;current while it runs.
Float Function SweepBroken() Global
	float now = Utility.GetCurrentGameTime()
	float nextDue = -1.0
	int i = StorageUtil.FormListCount(None, "SLOVE_BrokenActors")
	while i > 0
		i -= 1
		Actor a = StorageUtil.FormListGet(None, "SLOVE_BrokenActors", i) as Actor
		int hours = 0
		if a
			hours = StorageUtil.GetIntValue(a, "SLOVE_BrokenPoints", 0)
		endif
		if hours <= 0
			;the actor is gone, or the break was ended some other way
			StorageUtil.FormListRemoveAt(None, "SLOVE_BrokenActors", i)
		else
			float last = StorageUtil.GetFloatValue(a, "SLOVE_LastSexTime", -1.0)
			if last < 0.0
				;no stamp to count from: the break runs from now
				last = now
				StorageUtil.SetFloatValue(a, "SLOVE_LastSexTime", now)
			endif
			float due = last + hours / 24.0
			if due <= now
				MarkRecovered(a)
			elseif nextDue < 0.0 || due < nextDue
				nextDue = due
			endif
		endif
	endwhile
	if nextDue < 0.0
		return -1.0
	endif
	return (nextDue - now) * 24.0
EndFunction

;How many actors are on that list (the console's "slovetest willpower" line)
Int Function BrokenCount() Global
	return StorageUtil.FormListCount(None, "SLOVE_BrokenActors")
EndFunction

;The exclusivity channel an actor's voice lines play on: "slove_pc" for the
;player, "slove_np<FormID>" for anyone else. The PC engine appends "_orgasm" for
;climax cries. Every place that plays a voice line and the one that has to STOP
;one (SLOVE_Director.DirectorOnMute) take the name from here.
String Function VoiceChannel(Actor a) Global
	if a == Game.GetPlayer()
		return "slove_pc"
	endif
	return "slove_np" + a.GetFormID()
EndFunction

;=== Voice lanes: the handle of the line last started on an actor's lane ===
;Two lanes per speaker: the moan / comment lane (VoiceChannel above) and the orgasm
;lane (the same name + "_orgasm", SLOVE_Voice). Written only by SLOVE_Director.PlaySound,
;the one door every voice line leaves through; read by SLOVE_Voice to let the player's
;reaction to the partner's climax wait for her own line instead of muting it. Whether a
;NEW line may cut a playing one is AudioUtil's call ([general] voice_no_interrupt), not
;decided here. AudioUtil handle ids restart at 1 with the game, so a handle written in
;an earlier game session is stamped with the real time it was written: a stamp from
;the future means the value is stale (a new launch), never a live line.
String Function LaneKey(String asChannel) Global
	if StringUtil.Find(asChannel, "_orgasm") > -1
		return "SLOVE_VoiceLaneOrgasm"
	endif
	return "SLOVE_VoiceLane"
EndFunction

Function SetLaneHandle(Actor a, String asChannel, Int aiHandle) Global
	string laneKey = LaneKey(asChannel) ;not "key": that is the vanilla Key form type
	StorageUtil.SetIntValue(a, laneKey, aiHandle)
	StorageUtil.SetFloatValue(a, laneKey + "At", Utility.GetCurrentRealTime())
EndFunction

;the handle still playing on the lane, or 0 when the lane is free
Int Function LanePlaying(Actor a, String asKey) Global
	int h = StorageUtil.GetIntValue(a, asKey, 0)
	if h <= 0
		return 0
	endif
	if StorageUtil.GetFloatValue(a, asKey + "At", 0.0) > Utility.GetCurrentRealTime() + 1.0
		return 0 ;written in an earlier game session: the id may now belong to someone else's line
	endif
	if AudioUtil.IsHandlePlaying(h)
		return h
	endif
	return 0
EndFunction

;wait for the actor's moan / comment lane to free up, at most afMaxSeconds.
;True when it is free, at once or within the wait.
Bool Function WaitForLane(Actor a, Float afMaxSeconds) Global
	int h = LanePlaying(a, "SLOVE_VoiceLane")
	if h <= 0
		return true
	endif
	float waited = 0.0
	while waited < afMaxSeconds
		Utility.Wait(0.2)
		waited += 0.2
		if !AudioUtil.IsHandlePlaying(h)
			return true
		endif
	endwhile
	return false
EndFunction

;=== Armor swap (port of Hentairim's BodySwitchtoLewdArmor / RestoreArmor) ===
;For the length of a scene an actor wears the scene version of what they have
;on. SLOVE/ArmorSwapping.json decides, in Hentairim's format (its
;HentairimDirector/ArmorSwapping.json reads unchanged):
;  "string": { "armorslots": "32,44,38" }    the biped slots that are looked at
;  "form":   { "<name of the worn armor>": "0x<id>|<plugin>" }    what replaces it
;The key is the armor's base NAME in LOWER CASE: JsonUtil lowercases the key it
;is asked for and then matches the file's keys exactly, so a key written with a
;capital is never found. GetName() is the base form's name (no tempering suffix,
;no player rename); a renamed or translated armor needs a line of its own.
;
;SwapArmor is called AFTER the framework has stripped, so it only ever sees what
;the scene left on. Each listed armor is taken off (it stays in the inventory)
;and one copy of its stand-in is added and put on; RestoreArmor puts the
;original back on and takes that one copy away again, so the inventory ends as
;it began whether the actor owned the stand-in already or not.
;
;What was swapped is written on the actor, not kept in a script: two form lists,
;the originals and the stand-ins (this block is the only place the
;SLOVE_ArmorSwap* keys are spelled). It survives a save made mid-scene, and
;RestoreArmor can be called from anywhere, any number of times.
;
;The callers pass the PLAYER only, as Hentairim did. An NPC puts an armor lying
;loose in their inventory straight back on, which would undo the swap.

String Function ArmorSwapFile() Global
	return "SLOVE/ArmorSwapping.json"
EndFunction

;The biped slot numbers (30 to 61) the file asks to be looked at
String[] Function ArmorSwapSlots() Global
	return PapyrusUtil.StringSplit(JsonUtil.GetStringValue(ArmorSwapFile(), "armorslots", ""), ",")
EndFunction

;The armor the file gives for a worn one. None when it lists none, or when the
;plugin it names is not installed.
Armor Function ArmorSwapFor(Armor akWorn) Global
	if akWorn == None
		return None
	endif
	string wornName = akWorn.GetName()
	if wornName == ""
		return None
	endif
	Armor standIn = JsonUtil.GetFormValue(ArmorSwapFile(), wornName, None) as Armor
	if standIn == akWorn
		return None
	endif
	return standIn
EndFunction

;How many armors of the actor are swapped right now
Int Function ArmorSwapCount(Actor a) Global
	return StorageUtil.FormListCount(a, "SLOVE_ArmorSwapBase")
EndFunction

;Put the actor into the scene versions of what they wear. Returns how many
;armors were exchanged, and 0 when a swap is already written on the actor: a
;scene picked up again after a game load must not swap the stand-ins in turn.
;Is this form a stand-in the armor swap put on this actor (and has not taken back)?
;For procedural stripping: a stand-in it took off is not put back on at scene end,
;because RestoreArmor is about to exchange it for the original anyway.
Bool Function IsArmorSwapStandIn(Actor a, Form akItem) Global
	return a != None && akItem != None && StorageUtil.FormListHas(a, "SLOVE_ArmorSwapStandIn", akItem)
EndFunction

Int Function SwapArmor(Actor a) Global
	if a == None || ArmorSwapCount(a) > 0
		return 0
	endif
	string[] slots = ArmorSwapSlots()
	int swapped = 0
	int i = 0
	while i < slots.Length
		int slot = slots[i] as int
		if slot >= 30 && slot <= 61
			Armor worn = a.GetWornForm(Armor.GetMaskForSlot(slot)) as Armor
			;an armor that covers several listed slots comes up once per slot. By
			;then it is off and its stand-in sits there (never swap that in turn),
			;or it could not be taken off and is still the same armor
			if worn && !StorageUtil.FormListHas(a, "SLOVE_ArmorSwapStandIn", worn) && !StorageUtil.FormListHas(a, "SLOVE_ArmorSwapBase", worn)
				Armor standIn = ArmorSwapFor(worn)
				if standIn
					;written down BEFORE anything moves: whatever cuts the three calls
					;below short, RestoreArmor finds both forms
					StorageUtil.FormListAdd(a, "SLOVE_ArmorSwapBase", worn)
					StorageUtil.FormListAdd(a, "SLOVE_ArmorSwapStandIn", standIn)
					a.AddItem(standIn, 1, true)
					a.UnequipItem(worn, false, true)
					a.EquipItem(standIn, false, true)
					swapped += 1
				endif
			endif
		endif
		i += 1
	endwhile
	if swapped > 0
		RefreshWornArmor(a)
	endif
	return swapped
EndFunction

;Put back what SwapArmor exchanged and take the stand-ins away again. Returns
;how many armors went back on. One native when nothing is swapped. The two lists
;are emptied one form per native and independently of each other, so two callers
;at once handle every form once, and a list that lost an entry (the plugin of a
;stand-in removed mid-swap) does not throw the other one off.
Int Function RestoreArmor(Actor a) Global
	if a == None
		return 0
	endif
	int restored = 0
	;the originals first: each goes on over its stand-in, nothing is bare in between.
	;Counted once, then that many pops: a pop that finds the list emptied by another
	;caller hands back None, and the loop ends whatever the natives do
	int left = StorageUtil.FormListCount(a, "SLOVE_ArmorSwapBase")
	while left > 0
		left -= 1
		Form worn = StorageUtil.FormListPop(a, "SLOVE_ArmorSwapBase")
		;EquipItem on an armor the actor no longer has would CREATE one
		if worn && a.GetItemCount(worn) > 0
			a.EquipItem(worn, false, true)
			restored += 1
		endif
	endwhile
	int removed = 0
	left = StorageUtil.FormListCount(a, "SLOVE_ArmorSwapStandIn")
	while left > 0
		left -= 1
		Form standIn = StorageUtil.FormListPop(a, "SLOVE_ArmorSwapStandIn")
		if standIn && a.GetItemCount(standIn) > 0
			a.RemoveItem(standIn, 1, true)
			removed += 1
		endif
	endwhile
	if restored > 0 || removed > 0
		RefreshWornArmor(a)
	endif
	return restored
EndFunction

;While the free camera is on (SexLab's scene camera) the PLAYER's body is not
;redrawn after an equip - the case SLOVE_Expressions.AddTongue works around for
;the tongue. Queue the rebuild SexLab itself queues after its strip. Anyone
;else, and the player in any other camera, is redrawn by the equip.
Function RefreshWornArmor(Actor a) Global
	if a == Game.GetPlayer() && Game.GetCameraState() == 3
		a.QueueNiNodeUpdate()
	endif
EndFunction
