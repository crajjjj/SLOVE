Scriptname SLOVE_Voice extends ActiveMagicEffect
{SLO VE voice tracker. Port of Hentairim's IVDTSceneTrackerScript: runs on the
 player during a scene, drives the female (PC) voice engine, the male comment
 rotation, the orgasm reaction state machine and the voices-to-expressions sync
 ("HentaiScenario" StorageUtil key). All categories are AudioUtil category
 strings; the DLL resolves the actual voice slot per actor. Settings come from
 SLOVE.toml via SLOVE_Config ("voice." keys).
 FRAMEWORK-FREE since the variant unification: every SexLab read goes through
 SLOVE_Director's adapter API (docs/framework-adapter.md), so this ONE source
 serves both the P+ and classic script sets - it compiles once, ships in the
 FOMOD Core, and papyrus/classic/Source deliberately has no copy of it. Keep it
 that way: never reference a SexLab thread, animation, registry or alias type
 directly - the build's Assert-VariantTypes scans the pex and fails if one
 sneaks back in. (This docstring is embedded in the pex, which is why it spells
 none of those type names out.)}

;References
SexLabFramework Property SexLab Auto ;CK-filled
SLOVE_Director Property MasterScript Auto ;CK-filled
Spell Property SceneTrackerSpell Auto ;CK-filled

Actor actorWithSceneTrackerSpell = None
Actor mainFemaleActor = None
Actor mainMaleActor = None
;per-scene implement caches ("?" / 0 = not asked yet) - see LeadImplement / PartnerImplement
String LeadImplementCache = "?"
int PartnerStraponCache = 0
;PPAPlace's last contradicting hole per direction (its two-sample debounce)
String PPAPrevPlaceRcv = ""
String PPAPrevPlaceGiv = ""
String PPAPrevPlaceOwn = "" ;the same two-read rule for a non-lead speaker's own site (ResolveSpeakerAct)
;--- voice-all-actors: every male in the scene may speak with his own AudioUtil slot
Actor[] sceneMales                 ;all non-PC males (incl. schlonged females)
Bool mainMaleIsVoiced = false      ;true only when mainMaleActor is a human male/schlonged futa; the partner fallback (e.g. a creature) must stay silent
Actor lastPartnerOrgasmActor = None   ;who climaxed last - post-nut lines come from him
Float lastSecondaryLineTime        ;scene time a non-lead male last spoke
Float secondaryLineCooldown        ;randomized pause between non-lead lines
;--- female NPC partners: non-PC human females voice their own moans on their own F2-F10 slot.
;The engine's lead female is ALWAYS the PC; this is the secondary channel for everyone else.
Actor[] sceneFemales               ;all non-PC human females (not males/schlongs, not creatures)
Float lastFemaleLineTime           ;scene time a female NPC bystander last spoke
Float femaleLineCooldown           ;randomized pause between female-NPC bystander lines
Float lastPartnerFemaleLineTime    ;scene time the female PARTNER (mainMaleActor role slot) last spoke
Float partnerFemaleLineCooldown    ;randomized pause between her lines (PlayFemalePartnerComments)
Bool partnerIsVoicedFemale = false ;cached per scene: the partner role slot holds a voiced human female
Bool sceneHasPenetrator = false    ;any male (PC included) or creature in the scene - the bystander no-PPA grunt gate
Float npcdepthintense              ;voice.npcdepthintense: HER measured PPA depth at/above which her pools go intense (0 = off, scene flag only)
Float npccommentchance             ;voice.npccommentchance: fraction of NPC beats allowed to be full SPOKEN lines rather than non-verbal sounds
;--- creature ambience: voiced creatures (C-slots via [race_map]) pant/growl on a cadence
Actor[] sceneCreatures
Float lastCreatureBreathTime
Float creatureBreathCooldown
int enablecreaturebreathing
float creaturebreathmininterval
float creaturebreathmaxinterval
;--- male ambience: non-PC males moan on a cadence, the male mirror of the above
int enablemalemoaning
float malemoanmininterval
float malemoanmaxinterval
Float lastMaleMoanTime
Float maleMoanCooldown
;--- voice cadence (SLOVE.toml voice.pcmoan*interval, voice.npcfemalemoan*interval). The
;literals are the values these were hardcoded to up to 0.7.5, and what a scene runs on
;until its config is read
float pcmoanmininterval = 1.0          ;silence after one of the PC's lines before her next, calm stages
float pcmoanmaxinterval = 2.0
float pcmoanintensemininterval = 0.4   ;the same on intense stages
float pcmoanintensemaxinterval = 1.3
float npcfemalemoanmininterval = 6.0   ;pause between a female NPC's voice beats (her partner chain, the bystanders)
float npcfemalemoanmaxinterval = 14.0
Int voiceAllActors = 1             ;SLOVE.toml "voice.voiceallactors"
Actor playerCharacter = None

Int ThreadID = -1
string CurrentSceneid = ""
bool GreetedMalePartner = false

;Config

Bool maleOnlyScene = False ;SLO VE: PC resolves to a male voice pack - female categories get remapped at the PlaySound boundary
Float hoursSinceLastSex = 0.0 ;For the main female. In game hours. Doesn't include current scene.
Int mainFemaleEnjoyment = 0
Int mainMaleEnjoyment = 0
Int partnerOrgasmCount = 0
Int femaleRecordedOrgasmCount = 0
Int locationOfLastPartnerOrgasm = 0 ;where his climax landed IN HER (CameInHole): 0 - nowhere / not set, 1 - oral, 2 - vaginal, 3 = anal
Int currentStage = -1 ;Current stage of the scene that is currently playing

Float timeOfLastStageStart = 0.0
Float timeOfLastPartnerOrgasm = -20.0
Float timeOfLastRecordedFemaleOrgasm = -20.0
;when her last climax STARTED. timeOfLastRecordedFemaleOrgasm moves to the cry's end
;for the 8 s "close again" guard; whose climax came later is judged on this one
Float timeOfFemaleOrgasmStart = -20.0
;when her reaction to her own climax last ended on an After Orgasm Comments line:
;the scene-end orgasm comment skips that folder for 10 s after it
Float timeOfLastAfterOrgasmReaction = -20.0
Float timeOfLastRomanticRemark = 0.0
Int timesGaped = 0 ;Number of times the female has been gaped for the current scene
Int currentlyPlayingSoundCount = 0
Int currentlyPlayingSoundCountMale = 0
;for new anim stage label
string Primarystagelabel = ""
bool teasedClosetoorgasm = false
bool ASLpreviouslyintense = False
bool commentedcumlocation = false
bool commentedorgasmremark = false
Bool ASLCurrentlyintense = false
Bool ASLTagIntense = false     ;authored-tag/label intensity baseline; enjoyment overlays it (see SyncStageState)
Bool intenseFromBarOnly = false ;voice.intense_from_bar_only - drop the authored-tag path, gate intensity on the enjoyment bar alone (SLSO-style)
int intenseenjoyment           ;PC enjoyment at/above which the voice goes intense (0 = off; on classic the Director's GetEnjoyment folds in the SLSO meter)

int CameInsideCount = 0
Bool ReacttoFemaleOrgasmNext = false
Bool ReacttoPartnerOrgasmNext = false

String PreviousSound = ""

Actor[] ActorsInPlay

int	EnableHugePPScenario
int	EnableVictimScenario
float	ChanceToCommentUnamused
float	ChanceToCommentonLeadinStage
float	ChanceToCommentonNonIntenseStage
float	chancetocommentonintensestage
float	ChanceToCommentononAttackingStage
float	ChanceToCommentonBlowjobStage
float	ChanceToCommentWhenCloseToOrgasm
float	ChanceToCommentWhenMaleCloseToOrgasm

int FemaleOrgasmHypeEnjoyment
int MaleOrgasmHypeEnjoyment
int EnableDDGagVoice
Int EnableMaleVoice
float ChanceForMaleToComment
int enablebrokenstatus

Keyword TNG_Gentlewoman
String VoiceVariation            ;resolved per scene from the PC's voice slot (AudioUtil.GetSlotVariation)
Bool ShouldInitialize = false
Faction SchlongFaction
int MoanOnly
int MouthBusyMoanOnly ;voice.mouthbusymoanonly: moan-only for the PC alone, and only while her mouth is on someone (QuietNow)

Float nextUpdateInterval = 1.0

Bool CommentedClosetoOrgasm = false

int hypebeforeorgasm

Event OnEffectStart(Actor akTarget, Actor akCaster)
	playerCharacter = Game.GetPlayer()
	actorWithSceneTrackerSpell = akTarget
	mainFemaleActor = playerCharacter ;Temporary default until FindActorsAndVoices is called
	PerformInitialization()

EndEvent

Event OnEffectFinish(Actor akTarget, Actor akCaster)
	;SLO VE: nothing to release - the Hentairim stage-advance handshake is gone
endevent

int EnablePrintDebug
int useblowjobsoundforkissing
float	pcvolume
float	partnervolume
float	orgasmvolume

Function InitializeConfigValues()

	ActorsInPlay = MasterScript.GetPositions()
	;SLO VE: dropped - donotadvance* keys (stage-advance handshake), chancetoorgasmsquirt /
	;enablethickcumleak / chancetoleakthickcum (cum shaders)
	enablebrokenstatus = SLOVE_Config.GetInt("resistance.enablebrokenstatus", 1)
	EnableHugePPScenario = SLOVE_Config.GetInt("voice.enablehugeppscenario",1)
	EnableVictimscenario = SLOVE_Config.GetInt("voice.enablevictimscenario",1)
	ChanceToCommentUnamused = SLOVE_Config.GetInt("voice.chancetocommentunamused",15) as float/100
	ChanceToCommentonLeadinStage = SLOVE_Config.GetInt("voice.chancetocommentonleadinstage",8) as float/100
	ChanceToCommentonNonIntenseStage = SLOVE_Config.GetInt("voice.chancetocommentonnonintensestage",22) as float /100
	chancetocommentonintensestage = SLOVE_Config.GetInt("voice.chancetocommentonintensestage",25) as float /100
	ChanceToCommentononAttackingStage = SLOVE_Config.GetInt("voice.chancetocommentononattackingstage",22) as float /100
	ChanceToCommentonBlowjobStage = SLOVE_Config.GetInt("voice.chancetocommentonblowjobstage",15) as float /100
	ChanceToCommentWhenCloseToOrgasm = SLOVE_Config.GetInt("voice.chancetocommentwhenclosetoorgasm",45) as float /100
	ChanceToCommentWhenMaleCloseToOrgasm = SLOVE_Config.GetInt("voice.chancetocommentwhenmaleclosetoorgasm",40) as float /100
	FemaleOrgasmHypeEnjoyment = SLOVE_Config.GetInt("voice.femaleorgasmhypeenjoyment",75)
	intenseenjoyment = SLOVE_Config.GetInt("voice.intenseenjoyment", 50)
	intenseFromBarOnly = SLOVE_Config.GetInt("voice.intense_from_bar_only", 1) == 1
	MaleOrgasmHypeEnjoyment = SLOVE_Config.GetInt("voice.maleorgasmhypeenjoyment",75)
	EnableDDGagVoice = SLOVE_Config.GetInt("voice.enableddgagvoice",1)
	EnableMaleVoice = SLOVE_Config.GetInt("voice.enablemalevoice",1)
	ChanceForMaleToComment = SLOVE_Config.GetInt("voice.chanceformaletocomment",30) as float /100
	enablecreaturebreathing = SLOVE_Config.GetInt("voice.creaturebreathing", 1)
	creaturebreathmininterval = SLOVE_Config.GetInt("voice.creaturebreathmininterval", 3) as float
	creaturebreathmaxinterval = SLOVE_Config.GetInt("voice.creaturebreathmaxinterval", 8) as float
	enablemalemoaning = SLOVE_Config.GetInt("voice.malemoaning", 1)
	malemoanmininterval = SLOVE_Config.GetInt("voice.malemoanmininterval", 5) as float
	malemoanmaxinterval = SLOVE_Config.GetInt("voice.malemoanmaxinterval", 12) as float
	;the PC's own cadence (NextUpdateInterval). The female NPC pair is read in
	;FindActorsAndVoices, which seeds their first pause before this function runs
	pcmoanmininterval = SLOVE_Config.GetFloat("voice.pcmoanmininterval", 1.0)
	pcmoanmaxinterval = SLOVE_Config.GetFloat("voice.pcmoanmaxinterval", 2.0)
	pcmoanintensemininterval = SLOVE_Config.GetFloat("voice.pcmoanintensemininterval", 0.4)
	pcmoanintensemaxinterval = SLOVE_Config.GetFloat("voice.pcmoanintensemaxinterval", 1.3)

	MoanOnly  = SLOVE_Config.GetInt("voice.moanonly",0)
	MouthBusyMoanOnly = SLOVE_Config.GetInt("voice.mouthbusymoanonly", 0)
	hypebeforeorgasm = SLOVE_Config.GetInt("voice.hypebeforeorgasm",0)
	useblowjobsoundforkissing = SLOVE_Config.GetInt("voice.useblowjobsoundforkissing",1)
	pcvolume = SLOVE_Config.GetInt("voice.pcvolume",60) as float /100
	partnervolume = SLOVE_Config.GetInt("voice.partnervolume",60) as float /100
	;orgasm cries ride their own volume bus (group pc_orgasm). Default = pcvolume, so
	;there is no behavior change unless the user sets voice.orgasmvolume in SLOVE.toml.
	orgasmvolume = SLOVE_Config.GetInt("voice.orgasmvolume", SLOVE_Config.GetInt("voice.pcvolume",60)) as float /100
	EnablePrintDebug =  SLOVE_Config.GetInt("voice.printdebug",0)

endfunction

Function PerformInitialization()

	ShouldInitialize = false

	;unduck all four voice groups - self-heal in case a previous scene's end
	;was interrupted between its duck and its delayed unduck
	AudioUtil.UnduckGroup("pc_low")
	AudioUtil.UnduckGroup("pc_high")
	AudioUtil.UnduckGroup("pc_orgasm")
	AudioUtil.UnduckGroup("partner_low")
	AudioUtil.UnduckGroup("partner_high")
	ThreadID = MasterScript.GetThreadID()

	FindActorsAndVoices()

	hoursSinceLastSex = SexLab.HoursSinceLastSex(mainFemaleActor)

	RegisterForTheEventsWeNeed()


	InitializeConfigValues()

	;hypebeforeorgasm (Hentairim's edging port) is DEPRECATED - it breaks SLSO.
	;It disabled the SexLab orgasm to hold back climax while "hype" lines played,
	;but SLO VE dropped the release choreography that later fired the held orgasm,
	;so SLSO's meter pinned at 100% forever (its auto-orgasm bails on NoOrgasm and
	;never resets enjoyment). Always enable the orgasm now; warn if a config still
	;sets the flag so its owner knows it is a no-op.
	if hypebeforeorgasm == 1
		SLOVE_Utils.WritetoErrorlogs("SLOVE", "voice.hypebeforeorgasm is deprecated and ignored - it froze SLSO's orgasm at 100%. Set it to 0 in SLOVE.toml to silence this warning.")
	endif

	;set volume

	AudioUtil.SetGroupVolume("partner_low", partnervolume)
	AudioUtil.SetGroupVolume("partner_high", partnervolume)
	AudioUtil.SetGroupVolume("pc_low", pcvolume)
	AudioUtil.SetGroupVolume("pc_high", pcvolume)
	AudioUtil.SetGroupVolume("pc_orgasm", orgasmvolume)


	CurrentSceneid = MasterScript.GetActiveSceneId()
	currentstage = MasterScript.GetStageNum()
	timeOfLastStageStart = MasterScript.GetTimeTotal()

	ishugepp = ishugePP()
	UpdateLabels(PCPosition) ;update only for PC

	if stringutil.find(Labelsconcat ,"1F") > -1 || IsGettingInsertedBig()
		ASLTagIntense = true
	else
		ASLTagIntense = false
	endif
	;overlay enjoyment onto the label baseline so a high-enjoyment PC reads
	;intense even on a soft-tagged stage (mirrors classic; the OnUpdate loop refreshes
	;it every tick so rising enjoyment flips intense mid-stage, not only at stage change)
	ASLCurrentlyintense = (intenseenjoyment > 0 && mainFemaleEnjoyment >= intenseenjoyment) || (ASLTagIntense && !intenseFromBarOnly)

	if currentstage <= 2
		ReactedtoFemaleOrgasmThisSession = false
		ReactedtoPartnerOrgasmThisSession = false
		teasedClosetoorgasm = false
	endif

	DirectorLastLabelTime = MasterScript.GetDirectorLastLabelTime()
	printdebug("Stage is intense? : " + ASLCurrentlyintense)



	;TNG (only the Gentlewoman keyword - hasSchlong futa check)
	if SLOVE_Utils.isDependencyReady("TheNewGentleman.esp") && !TNG_Gentlewoman
		TNG_Gentlewoman = Game.GetFormFromFile(0xFF8, "TheNewGentleman.esp") as Keyword
	endif

	;Set Schlong Faction
	if SLOVE_Utils.isDependencyReady("Schlongs of Skyrim.esp")
		schlongfaction = Game.GetFormFromFile(0xAFF8 , "Schlongs of Skyrim.esp") as Faction

		if !schlongfaction
			SLOVE_Utils.WritetoErrorlogs("SLOVE" , "Schlong Faction Not Found. Ensure Mod is Properly Installed and Schlongs of Skyrim.esp Plugin Enabled")
		endif
	endif
	;SLO VE: dropped - HentairimResistance faction resolution (resistance module is not part of SLO VE)

	printdebug("initialized complete")

	RegisterForSingleUpdate(Utility.RandomFloat(0.5, 1.0))
EndFunction


int PCPosition
Bool ReactedtoPartnerOrgasmThisSession
Bool ReactedtoFemaleOrgasmThisSession

;true for anyone who can speak from a male voice slot: a male, or a schlonged
;futa (SOS faction / TNG Gentlewoman) - the shared predicate for the male
;identification, the rotation pool and the orgasm routing
Bool Function IsVoicedMale(Actor a)
	return MasterScript.IsMale(a) || hasSchlong(a)
EndFunction

Function FindActorsAndVoices()

	;new cast: forget what the implement caches and the PPA hole debounce knew
	LeadImplementCache = "?"
	PartnerStraponCache = 0
	PPAPrevPlaceRcv = ""
	PPAPrevPlaceGiv = ""
	PPAPrevPlaceOwn = ""

	Actor[] actorList = MasterScript.GetPositions()
	Int actorCount = actorList.Length
	Int actorIndex = 0

	;SLO VE: no voice aliases - AudioUtil resolves the slot from the actor at play
	;time, so this only identifies actors. The PC is always the "main female".
	;One pass buckets everyone: the PC (position only), voiced males (the lead male
	;is the first one found; PickSpeakingMale() rotates lines between all of them),
	;voiced creatures (a resolvable C-slot via [race_map], for the Breathing
	;ambience) and voiced human female NPCs (every female resolves to at least F0
	;stock moans, so the slot guard is defensive - a pooled NPC lands on her F2-F10
	;pack, an unmapped one on stock, but never silent).
	voiceAllActors = SLOVE_Config.GetInt("voice.voiceallactors", 1)
	;PPA-side NPC tuning: depth threshold for HER intense pools (PPA's working
	;range is roughly 2 shallow - 10 deep), and how often an NPC beat may be a
	;spoken comment line instead of a non-verbal sound
	npcdepthintense = SLOVE_Config.GetFloat("voice.npcdepthintense", 6.0)
	npccommentchance = SLOVE_Config.GetFloat("voice.npccommentchance", 0.35)
	sceneMales = PapyrusUtil.ActorArray(0)
	sceneFemales = PapyrusUtil.ActorArray(0)
	sceneCreatures = PapyrusUtil.ActorArray(0)

	sceneHasPenetrator = false
	While actorIndex < actorCount
		Actor actorInQuestion = actorList[actorIndex]
		if actorInQuestion == playerCharacter
			PCPosition = actorIndex
		elseif IsVoicedMale(actorInQuestion)
			sceneHasPenetrator = true
			If mainMaleActor == None
				mainMaleActor = actorInQuestion
				mainMaleIsVoiced = true
			EndIf
			sceneMales = PapyrusUtil.PushActor(sceneMales, actorInQuestion)
		elseif Sexlab.GetGender(actorInQuestion) > 1
			sceneHasPenetrator = true ;voiced or not - the composition rule cares about anatomy, not slots
			if AudioUtil.GetSlotForActor(actorInQuestion) != ""
				sceneCreatures = PapyrusUtil.PushActor(sceneCreatures, actorInQuestion)
			endif
		elseif AudioUtil.GetSlotForActor(actorInQuestion) != ""
			sceneFemales = PapyrusUtil.PushActor(sceneFemales, actorInQuestion)
		endif
		actorIndex += 1
	EndWhile

	;fallback keeps the enjoyment/scene logic fed, but a partner picked this way
	;(creature scenes land here) has no human voice - mainMaleIsVoiced stays false
	;so AllowMaleVoice() never gives him lines (Hentairim's mainMaleVoice!=None gate)
	if mainMaleActor == None && actorList.length > 1
		if mainFemaleActor == actorList[0]
			mainMaleActor = actorList[1]
		else
			mainMaleActor = actorList[0]
		endif
	endif

	;SLO VE: replaces the FakeFemaleVoice.SetUpVoiceFromMaleVoice alias hack.
	;When the PC (the "female" voice engine's actor) is male, every female
	;category is remapped to its male counterpart at the PlaySound boundary.
	maleOnlyScene = IsVoicedMale(playerCharacter)
	if maleOnlyScene
		sceneHasPenetrator = true ;a male (or schlonged) PC counts too
	endif

	;cached once per scene: does the partner role slot hold a voiced human female?
	;(the orgasmerIsVoicedFemaleNPC predicate.) PlayFemalePartnerComments runs every
	;update tick, so its guard must be internal - paid one time here instead of
	;three external calls per tick for the life of the scene
	partnerIsVoicedFemale = false
	if mainMaleActor != None && !mainMaleIsVoiced
		partnerIsVoicedFemale = !IsVoicedMale(mainMaleActor) && Sexlab.GetGender(mainMaleActor) <= 1 && AudioUtil.GetSlotForActor(mainMaleActor) != ""
	endif

	lastPartnerOrgasmActor = None
	lastSecondaryLineTime = 0.0
	secondaryLineCooldown = Utility.RandomFloat(6.0, 14.0)
	lastMaleMoanTime = 0.0
	maleMoanCooldown = Utility.RandomFloat(2.0, 5.0) ;first male moan comes early
	;read here, not in InitializeConfigValues: that runs after this seed
	npcfemalemoanmininterval = SLOVE_Config.GetInt("voice.npcfemalemoanmininterval", 6) as float
	npcfemalemoanmaxinterval = SLOVE_Config.GetInt("voice.npcfemalemoanmaxinterval", 14) as float
	lastFemaleLineTime = 0.0
	femaleLineCooldown = FemaleNPCPause()
	lastPartnerFemaleLineTime = 0.0
	partnerFemaleLineCooldown = FemaleNPCPause()
	lastCreatureBreathTime = 0.0
	creatureBreathCooldown = Utility.RandomFloat(2.0, 5.0) ;first breath comes early
	printdebug("scene females voiced (NPC): " + sceneFemales.length)
	printdebug("scene creatures voiced: " + sceneCreatures.length)

	; Variation is a per-pack property, read from the PC's resolved voice slot: a
	; Variation-B pack in F1 (e.g. Aika) drives the B dispatch while A packs stay on
	; the collapsed set. The slot's variation field is the SOLE source of truth - a B
	; pack must declare variation = "B" on its slot (see the SLOVE_zpack_*.toml overlays).
	VoiceVariation = SLOVE_Utils.DispatchVariation(AudioUtil.GetSlotVariation(AudioUtil.GetSlotForActor(mainFemaleActor)))
	printdebug("mainfemaleactor :" + mainFemaleActor.getleveledactorbase().GetName())
	printdebug("mainfemaleactor Voice Variation:" + VoiceVariation)
	printdebug("mainmaleactor :" + mainMaleActor.getleveledactorbase().GetName())
	printdebug("scene males voiced: " + sceneMales.length + " | voiceAllActors=" + voiceAllActors + " | maleOnlyScene=" + maleOnlyScene)
EndFunction

;Weighted rotation for regular male lines: the lead speaks most of the time, other
;males chime in occasionally. The randomized cooldown keeps secondary chatter
;spaced out, but it is soft - now and then a secondary line lands inside it
;anyway, so voices can occasionally overlap like a real group would
Actor Function PickSpeakingMale()
	if voiceAllActors != 1 || sceneMales.length <= 1
		return mainMaleActor
	endif
	if Utility.RandomInt(1, 100) <= 60
		return mainMaleActor
	endif
	Float now = MasterScript.GetTimeTotal()
	if now - lastSecondaryLineTime < secondaryLineCooldown && Utility.RandomInt(1, 100) > 25
		return mainMaleActor
	endif
	Actor pick = sceneMales[Utility.RandomInt(0, sceneMales.length - 1)]
	if pick == None || pick == mainMaleActor
		return mainMaleActor
	endif
	lastSecondaryLineTime = now
	secondaryLineCooldown = Utility.RandomFloat(6.0, 14.0)
	return pick
EndFunction

;Rotation for secondary FEMALE NPC lines. Independent cooldown from the male one;
;returns None outside the cooldown or when no voiced female NPC is present, so the
;caller no-ops most ticks - these are ambience, not the lead PC female's beat.
;BYSTANDERS ONLY: a female partner filling the mainMaleActor role slot is excluded
;here and voiced by PlayFemalePartnerComments instead - the female mirror of how
;PickSpeakingMale hands the lead male back to his own chain.
Actor Function PickSpeakingFemale()
	if sceneFemales.length == 0
		return None
	endif
	Float now = MasterScript.GetTimeTotal()
	if now - lastFemaleLineTime < femaleLineCooldown
		return None
	endif
	Actor[] bystanders = PapyrusUtil.RemoveActor(sceneFemales, mainMaleActor)
	if bystanders.length == 0
		return None ;the only female NPC is the partner - her chain has her
	endif
	Actor pick = bystanders[Utility.RandomInt(0, bystanders.length - 1)]
	if pick == None
		return None
	endif
	lastFemaleLineTime = now
	femaleLineCooldown = FemaleNPCPause()
	return pick
EndFunction

;the pause before a female NPC's next voice beat (voice.npcfemalemoan*interval). A
;longest below the shortest gives the shortest.
Float Function FemaleNPCPause()
	if npcfemalemoanmaxinterval < npcfemalemoanmininterval
		return npcfemalemoanmininterval
	endif
	return Utility.RandomFloat(npcfemalemoanmininterval, npcfemalemoanmaxinterval)
EndFunction

;Voice a female NPC BYSTANDER - a voiced human female who is neither the lead (the
;PC) nor the lead's opposite number (PlayFemalePartnerComments has her). Ambience
;on her resolved F2-F10 pool slot, tracking the scene's soft/intense state - and
;act-NEUTRAL by default: the scene labels describe the lead and her partner and
;say nothing about a third woman, so the old hardcoded "Penetrated Grunt" was a
;guess, and the loud kind to get wrong (the only-penetrated-grunts reports - a
;woman grunting as if penetrated through a scene the lead's own chain classified
;as non-penetrative). She grunts only when PPA actually measures her penetrated;
;otherwise she breathes. She is passed as actorMakingSound (NOT the PC), so
;PlaySound routes her through the partner branch - partner group, her own channel,
;no PC-expression drive. forceFemaleVoice keeps the categories female even when
;the PC is male (maleOnlyScene would otherwise remap them to male audio).
;PlaySound's own unconscious/necro guard still silences her if she is the target.
Function PlayFemaleNPCComments()
	;gated by the same voice.voiceallactors switch as the secondary males: 0 = only the
	;PC and lead partner are voiced, so female NPC bystanders stay silent too
	if voiceAllActors != 1
		return
	endif
	Actor speaker = PickSpeakingFemale()
	if speaker == None
		return
	endif
	;one PPA reading + her act, shared by the beat and (by the same derivation)
	;her fact string - the folder choice and the tags cannot disagree
	float[] snap = SLOVE_PPA.Read(speaker)
	String[] act = ResolveSpeakerAct(speaker, ppaSnap = snap)
	PlayFemaleNpcBeat(speaker, act, snap)
EndFunction

;=== the shared female-NPC beat ===
;One dispatcher for any female NPC line - the partner and bystander chains both
;land here once their pickers and cooldowns have spoken. `act` is HER side of
;the act (ResolveSpeakerAct: the lead's labels inverted for the partner, PPA's
;per-actor site/context where PPA can name it, empty when nothing measured);
;`snap` is her PPA reading (SLOVE_PPA.Read). The DECISION lives in
;SLOVE_NpcVoice.Decide - a pure table from (act, measurements, tone) to an
;(A-name, B-folder) pick - so this keeps only the stateful inputs and the play
;step. debugtext carries the on-disk B-folder name so a Variation-B pack
;voices her own line (per-actor VarB remap in PlaySound); an A / stock slot
;ignores it and resolves the camelCase A-name.
Function PlayFemaleNpcBeat(Actor a, String[] act, float[] snap)
	int ctx = SLOVE_PPA.CtxOf(snap)
	;unmeasured BYSTANDER in a scene with someone to do the penetrating: the
	;composition rule (an MFF extra keeps her plausible grunts; an all-female
	;scene falls through to breathing instead of grunting at nobody). The
	;partner never needs this - her act already carries the labels' answer.
	bool compositionGrunt = act[0] == "" && !SLOVE_PPA.HasSite(snap) && a != mainMaleActor && sceneHasPenetrator
	String[] pick = SLOVE_NpcVoice.Decide(act, NpcIntense(snap), ctx, FemaleNpcIsVictim(a, ctx), compositionGrunt, npccommentchance)
	PlaySound(pick[0], a, soundPriority = 1, waitForCompletion = False, debugtext = pick[1], forceFemaleVoice = true)
EndFunction

;Is this female NPC the scene's coerced party? The shared rule
;(SLOVE_NpcVoice.IsVictim): SexLab's submissive flag, else PPA's Aggressive
;context when nobody is flagged and it is not FemDom. Same EnableVictimScenario
;gate as the lead's FemaleIsVictim(), so turning the victim scenario off turns
;this off too. HasSubmissives is asked only when she is not flagged herself.
Bool Function FemaleNpcIsVictim(Actor a, Int ctx = 0)
	if a == None || EnableVictimScenario != 1
		return false
	endif
	bool flagged = MasterScript.IsSubmissive(a)
	return SLOVE_NpcVoice.IsVictim(flagged, flagged || MasterScript.HasSubmissives(), ctx)
EndFunction

;Voice the lead's FEMALE partner - the woman filling the mainMaleActor role slot
;(every F/F scene). She is the scene's co-star, not a bystander: BuildFacts and
;the orgasm recorder already treat her as the partner (orgasmerIsSecondaryFemale),
;and PickSpeakingFemale now leaves her to this chain - the female mirror of the
;voiced male partner's PlayMaleComments/PlayMaleMoaning. Her category comes from
;HER side of the act (ResolveSpeakerAct - the same derivation her facts carry),
;so the folder and the tags agree instead of hardcoding "Penetrated Grunt" onto
;a woman the facts call the giver. Deliberately NOT gated on
;voice.voiceallactors: 0 means "only the PC and the lead partner are voiced",
;and she IS the lead partner (the male partner's chain is likewise ungated).
Function PlayFemalePartnerComments()
	;per-tick guard is INTERNAL: the identity externals were paid once at scene
	;setup (partnerIsVoicedFemale rules out no-partner, voiced-male, creature and
	;unvoiced fallbacks)
	if !partnerIsVoicedFemale || TrackerRemoved
		return
	endif
	Actor partner = mainMaleActor
	Float now = MasterScript.GetTimeTotal()
	if now - lastPartnerFemaleLineTime < partnerFemaleLineCooldown
		return
	endif
	lastPartnerFemaleLineTime = now
	partnerFemaleLineCooldown = FemaleNPCPause()
	;kissing first, mirroring the lead's own dispatch order - the one symmetric
	;act, where the label speaks for both mouths. Same A-name + B-folder pair as
	;the lead's PlayKissingVarB. Everything else is the shared NPC beat.
	if IsKissing() && !IsRimming()
		PlaySound("MaleOrgasmReactionLover", partner, soundPriority = 1, waitForCompletion = False, debugtext = "Kissing", forceFemaleVoice = true)
		return
	endif
	float[] snap = SLOVE_PPA.Read(partner)
	String[] act = ResolveSpeakerAct(partner, ppaSnap = snap)
	PlayFemaleNpcBeat(partner, act, snap)
EndFunction

;Voiced creatures pant/growl on their own randomized cadence (intense stages
;halve the pause). Routed straight to the Director - the human PlaySound
;gating (chemistry, comment counters) is about lines, not ambience. The
;per-speaker channel is the same one the creature's Orgasm line uses, so a
;climax roar replaces a running breath instead of stacking on it.
Function PlayCreatureBreathing()
	if enablecreaturebreathing != 1 || sceneCreatures.length == 0 || TrackerRemoved
		return
	endif
	Float now = MasterScript.GetTimeTotal()
	if now - lastCreatureBreathTime < creatureBreathCooldown
		return
	endif
	Actor creature = sceneCreatures[Utility.RandomInt(0, sceneCreatures.length - 1)]
	if creature == None
		return
	endif
	lastCreatureBreathTime = now
	Float minPause = creaturebreathmininterval
	Float maxPause = creaturebreathmaxinterval
	if maxPause < minPause ;two separate settings: a longest below the shortest gives the shortest
		maxPause = minPause
	endif
	if ASLCurrentlyintense
		minPause = minPause / 2.0
		maxPause = maxPause / 2.0
	endif
	creatureBreathCooldown = Utility.RandomFloat(minPause, maxPause)
	printdebug("creature breathing: " + creature.getdisplayname())
	MasterScript.PlaySound("Breathing", creature, False, "partner_low", SLOVE_Utils.VoiceChannel(creature), BuildFacts(creature))
EndFunction

;Post-nut lines belong to whoever actually climaxed
Actor Function LastOrgasmedPartner()
	if lastPartnerOrgasmActor != None
		return lastPartnerOrgasmActor
	endif
	return mainMaleActor
EndFunction

;climax fact for her scene-end lines: whose climax the scene had, as far as SLO VE
;heard it (SexLabOrgasmSeparate only - no event, no fact; a missing fact falls to
;the untagged lines, a guessed one would make a line lie). ONE fact: AudioUtil
;keeps the first token of an axis and drops the rest, so when both came the climax
;that STARTED later wins (her start stamp, not the cry-end one), a tie goes to hers.
;Counted, not read off lastPartnerOrgasmActor:
;that one is set for a voiced male only, and a creature's or a woman's climax
;counts here too (RecordPartnerOrgasm)
String Function EndingClimaxFacts()
	if femaleRecordedOrgasmCount > 0 && (partnerOrgasmCount == 0 || timeOfFemaleOrgasmStart >= timeOfLastPartnerOrgasm)
		return "mine"
	elseif partnerOrgasmCount > 0
		return "theirs"
	endif
	return ""
EndFunction

;his post-nut line at the scene end is said in his voice, fact from his side:
;"mine" when the speaker is the partner who actually came, else "theirs" if she did
String Function HisEndingClimaxFacts()
	if lastPartnerOrgasmActor != None
		return "mine"
	elseif femaleRecordedOrgasmCount > 0
		return "theirs"
	endif
	return ""
EndFunction

Function RegisterForTheEventsWeNeed()

	RegisterForModEvent("AnimationEnd", "OnSceneEnd")

	RegisterForModEvent("SexLabOrgasmSeparate", "OnActorOrgasm")

EndFunction


Event OnSceneEnd(string eventName, string argString, float argNum, form sender);
	If argString as Int != ThreadID ;If true, this isn't our scene that just ended but another scene. So, ignore it.
		Return
	EndIf
	RemoveTracker()

EndEvent

Function ASLEndScene()	;manually end scene

	RemoveTracker()

endfunction

Event OnActorOrgasm(Form actorRef, Int thread)

	If thread != ThreadID  || actorWithSceneTrackerSpell != mainFemaleActor
		printdebug("Exiting early: Thread mismatch, wrong actor, or orgasm cooldown active.")
		Return
	EndIf
	Actor actorHavingOrgasm = actorRef as Actor
	printdebug("Actor having orgasm: " + actorHavingOrgasm)
	bool orgasmerIsVoicedMale = actorHavingOrgasm != mainFemaleActor && IsVoicedMale(actorHavingOrgasm)
	;creatures with a mapped AudioUtil slot (C1-C10 via [race_map]) have a climax
	;line too - but they must NOT become lastPartnerOrgasmActor: post-nut talk would
	;try to resolve human categories from a creature slot and come out silent
	bool orgasmerIsVoicedCreature = actorHavingOrgasm != mainFemaleActor && Sexlab.GetGender(actorHavingOrgasm) > 1 && AudioUtil.GetSlotForActor(actorHavingOrgasm) != ""
	;a voiced human female (not the PC, not male/schlonged, not creature): she cries on
	;her own pool slot when she climaxes - drives her cry line below
	bool orgasmerIsVoicedFemaleNPC = actorHavingOrgasm != mainFemaleActor && !IsVoicedMale(actorHavingOrgasm) && Sexlab.GetGender(actorHavingOrgasm) <= 1 && AudioUtil.GetSlotForActor(actorHavingOrgasm) != ""
	;...and a SECONDARY one: a voiced female who is NOT the partner (mainMaleActor) - a
	;third+ bystander. Her climax is only her own cry; it must NOT count as the partner's
	;orgasm. The partner slot is often a female substituting for the male, so the partner
	;(== mainMaleActor) is NOT secondary and DOES record.
	bool orgasmerIsSecondaryFemale = orgasmerIsVoicedFemaleNPC && actorHavingOrgasm != mainMaleActor
	if orgasmerIsVoicedMale
		lastPartnerOrgasmActor = actorHavingOrgasm ;post-nut lines resolve from his voice slot
	endif

	printdebug("Processing in Non-Linear Scene or Spontaneous Orgasm branch.")

	If actorHavingOrgasm != mainFemaleActor
		printdebug("Partner orgasm detected (non-PC). Recording and reacting.")
		;record the partner's climax - skip ONLY a secondary female bystander (see
		;orgasmerIsSecondaryFemale). The partner (mainMaleActor, often a female
		;substitute), secondary males, and creatures all still count toward pacing.
		if !orgasmerIsSecondaryFemale
			RecordPartnerOrgasm(actorHavingOrgasm)
		endif

		if (IsSuckingoffOther() || IsgettingPenetrated()) && (orgasmerIsVoicedMale || orgasmerIsVoicedCreature)
			printdebug("Playing DefaultMaleOrgasm sound.")
			PlaySound("Orgasm", mainFemaleActor, soundPriority = 3, waitForCompletion = False, debugtext ="DefaultMaleOrgasm", voiceActor = actorHavingOrgasm, extraFacts = "mine")
		endif

		;female NPC partner climax: voice HER Orgasm on her own slot/channel.
		;actorMakingSound = the NPC, so PlaySound routes her through the partner
		;branch (partner_high at priority 3, her own channel, no PC-expression
		;drive). forceFemaleVoice keeps the category female in a male-PC scene;
		;"Orgasm" resolves against her pack directly (folder normalize-matches).
		;A gagged or unconscious-victim NPC is still caught by PlaySound's guards.
		if orgasmerIsVoicedFemaleNPC
			printdebug("Playing female NPC orgasm sound.")
			PlaySound("Orgasm", actorHavingOrgasm, soundPriority = 3, waitForCompletion = False, debugtext = "Orgasm", forceFemaleVoice = true, extraFacts = "mine")
		endif

		if SLOVE_Utils.IsHandlingMaleOrgasm(MainFemaleActor)
			PrintDebug("[ProcessSpontaneousOrgasm] Skipped because MainFemaleActor is already HandlingMaleOrgasm.")
			return
		EndIf

		if SLOVE_Utils.IsOrgasming(mainFemaleActor)
			PrintDebug("[ProcessSpontaneousOrgasm] Skipped because MainFemaleActor is currently orgasming.")
			return
		EndIf

		SLOVE_Utils.SetHandlingMaleOrgasm(MainFemaleActor, true)

		;voice.mouthbusymoanonly: with her mouth on someone she makes no gasp or line at the
		;partner's climax (the cum effects below still apply)
		bool herquiet = MoanOnly != 1 && QuietNow()
		if mainFemaleEnjoyment <= FemaleOrgasmHypeEnjoyment
			if CurrentPenetrationLvl() > 1
				;HasCock: the size remark and the cum leak are about someone who spilled
				if ishugepp && (actorHavingOrgasm == mainMaleActor || Sexlab.GetGender(actorHavingOrgasm) > 1) && HasCock(actorHavingOrgasm)
					if herquiet
						;nothing: her mouth is busy
					elseif voicevariation == "B" && MoanOnly == 1
						;the B folder is a spoken line: moan-only gets the yelp instead
						PlaySound("AfterGape", mainFemaleActor, soundPriority = 2 , debugtext = "KneeJerk Intense", extraFacts = "theirs")
					elseif voicevariation == "B"
						;Insertion Over The Top
						PlaySound("InsertionAnalExcited", mainFemaleActor, debugtext="Insertion Over The Top", extraFacts = "theirs")
					else
						PlaySound("SurprisedByMaleOrgasm", mainFemaleActor, soundPriority = 3 , debugtext ="SurprisedByMaleOrgasm", extraFacts = "theirs")
					endif
					ASLAddThickCumleak()
					if Utility.randomint(1,5) == 1
						ASLAddCumPool()
					endif
				else
					if herquiet
						;nothing: her mouth is busy
					elseif voicevariation == "B" && femaleisvictim()
						;kneejerk intense
						PlaySound("AfterGape", mainFemaleActor, soundPriority = 2 , debugtext = "KneeJerk Intense", extraFacts = "theirs")
					else
						PlaySound("Oh", mainFemaleActor, soundPriority = 3 , debugtext= "KneeJerk", extraFacts = "theirs")
					endif
				endif

			elseif IsStimulatingOthers()
				printdebug("Playing kneejerk sound.")
				if herquiet
					;nothing: her mouth is busy
				elseif voicevariation == "B"
					;KneeJerk
					PlaySound("Oh", mainFemaleActor, soundPriority = 3 , debugtext= "KneeJerk", extraFacts = "theirs")
				else
					PlaySound("Oh", mainFemaleActor, soundPriority = 3 , debugtext= "MaleOrgasmNonOral", extraFacts = "theirs")
				endif
			ElseIf IsSuckingoffOther() && HasCock(actorHavingOrgasm) ;a bystander woman's climax fills no mouth
				Utility.Wait(Utility.RandomFloat(0.5, 1.5))
				printdebug("Playing MaleOrgasmOral sound.")
				if herquiet
					;her mouth is on him: the oral beat at the reaction's priority (a priority 0
					;line from this event is dropped behind the one she is in)
					PlaySound("BlowjobActionIntense", mainFemaleActor, soundPriority = 3 , debugtext = "Blowjob Action Intense", extraFacts = "theirs", actDir = "giv", actPlace = "oral")
				elseif voicevariation == "B" && MoanOnly == 1
					;the B folder is a spoken line: moan-only keeps her mouth on him
					PlayMoanonlyVarB()
				elseif voicevariation == "B"
					;Male Orgasmed Inside Mouth
					PlaySound("MaleOrgasmOral", mainFemaleActor, soundPriority = 3 , debugtext= "Male Orgasmed Inside Mouth", extraFacts = "theirs", actDir = "giv", actPlace = "oral")
				else
					PlaySound("MaleOrgasmOral", mainFemaleActor, soundPriority = 3 , debugtext= "MaleOrgasmOral", extraFacts = "theirs", actDir = "giv", actPlace = "oral")
				endif
			elseif ishugepp && HasCock(actorHavingOrgasm)
				printdebug("Playing SurprisedByMaleOrgasm sound.")
				if herquiet
					;nothing: her mouth is busy
				elseif voicevariation == "B" && MoanOnly == 1
					;spoken B folder: moan-only gets the yelp instead
					PlaySound("AfterGape", mainFemaleActor, soundPriority = 2 , debugtext = "KneeJerk Intense", extraFacts = "theirs")
				elseif voicevariation == "B"
					;Insertion Over The Top
					PlaySound("InsertionAnalExcited", mainFemaleActor, debugtext="Insertion Over The Top", extraFacts = "theirs")
				else
					PlaySound("SurprisedByMaleOrgasm", mainFemaleActor, soundPriority = 3 , debugtext ="SurprisedByMaleOrgasm", extraFacts = "theirs")
				endif
			EndIf
		endif

		if Utility.RandomFloat(0.0, 1.0) <= 0.5 && actorHavingOrgasm == mainMaleActor && !ReactedtoPartnerOrgasmThisSession
			printdebug("Setting ReacttoPartnerOrgasmNext to true.")
			ReacttoPartnerOrgasmNext = true
			ReactedtoPartnerOrgasmThisSession = true
		endif


		SLOVE_Utils.SetHandlingMaleOrgasm(MainFemaleActor, false)

	ElseIf actorHavingOrgasm == mainFemaleActor

		if SLOVE_Utils.IsOrgasming(MainFemaleActor)
			return
		endif

		SLOVE_Utils.SetOrgasming(MainFemaleActor, true)
		printdebug("Female orgasm detected (Non-linear).")
		;counted when her climax starts: the cry below waits for its sound, and an
		;orgasm comment decided meanwhile (PlayEndingVarB, once per scene) read no climax
		;of hers and lost "mine" for the scene
		RecordFemaleOrgasm()

		ASLAddOrgasmSSquirt()
		printdebug("Added orgasm squirt effect.")

		if !IsUnconcious()
			if MouthBusyMoanOnly == 1 && MouthBusy()
				;voice.mouthbusymoanonly: she comes with her mouth on someone. The Orgasm cry is
				;wordless but open-mouthed, so her climax is the muffled oral pool instead
				;(blowjob / licking / rimjob sounds), played at the orgasm cry's own priority
				printdebug("Female orgasm with her mouth busy: oral pool, no cry")
				PlayMouthBusyClimax()
			;moan-only on a B pack skips this arm: its B folder is a spoken line, and
			;the plain Orgasm cry below is the wordless one
			elseif CurrentPenetrationLvl() == 1 && !(QuietNow() && VoiceVariation == "B")
				printdebug("Playing MaleOrgasmOral sound")
				;HER climax, voiced over an oral act - "mine". (The identical calls in the
				;partner-orgasm branch above are his, and stay "theirs".) The direction is
				;asked for rather than assumed: this branch covers being sucked too.
				if VoiceVariation == "B"
					;Male Orgasmed Inside Mouth
					PlaySound("MaleOrgasmOral", mainFemaleActor, soundPriority = 3 , debugtext= "Male Orgasmed Inside Mouth", extraFacts = "mine", actDir = OralDir(), actPlace = "oral")
				else
					PlaySound("MaleOrgasmOral", mainFemaleActor, soundPriority = 3 , debugtext= "MaleOrgasmOral", extraFacts = "mine", actDir = OralDir(), actPlace = "oral")
				endif
			else
				;moan-only used to ask for "Oh" here, a name no B pack ships, so her
				;climax came out in the stock voice. Orgasm is wordless in every pack.
				printdebug("Playing FemaleOrgasm sound.")
				PlaySound("Orgasm", mainFemaleActor, soundPriority = 3, debugtext ="FemaleOrgasm", extraFacts = "mine")
			endif
		endif

		;hypebeforeorgasm re-disable removed - deprecated; it froze SLSO at 100%
		;by leaving the orgasm disabled with no release path (see OnEffectStart)

		CommentedClosetoOrgasm = false
		;stamped again now the cry is over: the 8 s "close again" guard counts from
		;the cry's end. The stamp at its start (RecordFemaleOrgasm above) covers an
		;update that was already running when the cry began. Recency at the scene
		;end reads timeOfFemaleOrgasmStart, which this leaves alone
		timeOfLastRecordedFemaleOrgasm = MasterScript.GetTimeTotal()
		ASLRemoveOrgasmSSquirt()
		printdebug("Removed orgasm squirt effect.")

		float ChancetoReact = 0.6
		if ASLCurrentlyintense
			ChancetoReact = ChancetoReact / 2
		endif

		if  Utility.RandomFloat(0.0, 1.0) <= ChancetoReact && !ReactedtoFemaleOrgasmThisSession
			printdebug("Setting ReacttoFemaleOrgasmNext to true.")
			ReacttoFemaleOrgasmNext = true
			ReactedtoFemaleOrgasmThisSession = true
		endif
		SLOVE_Utils.SetOrgasming(MainFemaleActor, false)
	EndIf

EndEvent


Event OnUpdate()
	printdebug(" Updating")

	;hold the whole cycle while a menu has the scene frozen (see GamePaused): the
	;line already playing rings out - cutting a moan mid-word is worse than letting
	;it finish - but nothing new starts until the menu closes, so the voice stops
	;walking ahead of an animation that isn't moving.
	if SLOVE_Utils.GamePaused()
		RegisterForSingleUpdate(0.5)
		return
	endif

	;the scene is over when the Director says so - asked every cycle, not only
	;caught in passing. AnimationisEnding() is up for 3s and a cycle spends longer
	;than that waiting on one line; OnSceneEnd needs an AnimationEnd carrying the
	;thread id read at our start. An engine that missed both talked on for good
	if Masterscript.AnimationisEnding() || !MasterScript.IsRunningScene(ThreadID)
		ASLEndScene()
		return ;the tracker is down: nothing below has a scene to run for
	endif

	if actorWithSceneTrackerSpell == mainFemaleActor

		if ShouldInitialize == true && currentstage == 1
			PerformInitialization()
		endif

		;update enjoyment
		mainFemaleEnjoyment = GetActorEnjoyment(mainFemaleActor)
		mainMaleEnjoyment = GetActorEnjoyment(mainMaleActor)
		printdebug(" PC Enjoyment = " + mainFemaleEnjoyment)
		printdebug(" main Male Enjoyment = " + mainMaleEnjoyment)
		;refresh the enjoyment->intense overlay with the value just read, so rising
		;enjoyment flips the scene to intense mid-stage (not only at a stage change).
		;intenseenjoyment (voice.intenseenjoyment, 0 = off) is the SLSO hot-voice threshold;
		;ASLTagIntense keeps an authored intense stage intense even when enjoyment dips.
		ASLCurrentlyintense = (intenseenjoyment > 0 && mainFemaleEnjoyment >= intenseenjoyment) || (ASLTagIntense && !intenseFromBarOnly)

		int failsafe = 0
		while MasterScript.isUpdating() && failsafe < 50 ;wait for director to finish updating
			Utility.wait(0.1)
			failsafe += 1
			printdebug("Waiting for Director to finish Updating")
		endwhile

		if SLOVE_Utils.IsOrgasming(mainFemaleActor)
			int orgasmfailsafe = 0
			while SLOVE_Utils.IsOrgasming(mainFemaleActor) && orgasmfailsafe < 30 ;cap: a stuck Orgasming flag must not hang the update loop forever
				Utility.wait(1)
				orgasmfailsafe = orgasmfailsafe + 1
			EndWhile
		endif

		;SLO VE: dropped - Hentairim's "DirectorAdvanceStage" StorageUtil gate. Its
		;director wrote that key to pace stage advances; SLO VE's never has, so the
		;read was always 0, the hold branch was empty and the wait loop unreachable
		;(field logs confirm: "Director Advance Stage :0" every tick).
		SyncStageState()

		;=========================run Dirty Talk & sex Effects=======================
		nextUpdateInterval = 0.1

		;male spoken dirty-talk (AllowMaleVoice returns false under moanonly)
		if AllowMaleVoice()
			PlayMaleComments()
		endif
		;ambient male-partner moaning, modeled on the creature-breathing layer: non-PC
		;males moan on their own cadence in EVERY scene - between dirty-talk lines, and
		;as the only male sound under moanonly (where PlayMaleComments is suppressed).
		PlayMaleMoaning()
		;the lead's FEMALE partner (F/F scenes: the woman in the mainMaleActor role
		;slot) voices her own side of the act on her pool slot - the female mirror
		;of the male partner's dirty-talk/moan chain above
		PlayFemalePartnerComments()
		;female NPC bystanders voice act-neutral ambience on their pool slots (no-ops
		;when there is no female bystander or inside the cooldown)
		PlayFemaleNPCComments()
		;creature partners pant/growl on their own cadence
		PlayCreatureBreathing()
		;SLO VE: dropped - the commented-out linear-scene pre/post orgasm choreography block
		;(LinearScenePlay* functions) - dead even in the source (linear scenes were never ported)

		;if gagged, override everything else. Every Play* below routes itself to its
		;VarB twin when the acting pack is Variation B (see the router at the top of
		;each function), so this chain only decides WHAT is happening, not which pack
		;dialect voices it.
		if HasDeviousGag(mainFemaleActor)

			if EnableDDGagVoice == 1
				PlayGaggedSound()
			endif
		elseif IsKissing() && !IsRimming() ;kissing (in a rim-tagged scene KIS is usually the
			;converted DB's stand-in for the rim lick - fall through to the Rimjob branch below)
			PlayKissing()
		elseif QuietNow()
			;moan-only, or voice.mouthbusymoanonly with her mouth on someone. This one
			;branch keeps every spoken beat below it away: the two orgasm-hype lines, the
			;two orgasm reactions, the oral comment rolls and the penetration comments
			if MoanOnly != 1
				;mouth busy: a reaction queued for this beat is skipped for good. Said on a
				;later stage it would be picked by THAT stage's act (a climax in her mouth
				;answered with a came-inside line once she is penetrated)
				;The once-per-scene guard is handed back with it, so a later climax with
				;her mouth free can still draw its reaction - only where one was queued:
				;a reaction already SAID keeps its guard
				if ReacttoFemaleOrgasmNext
					ReacttoFemaleOrgasmNext = false
					ReactedtoFemaleOrgasmThisSession = false
				endif
				if ReacttoPartnerOrgasmNext
					ReacttoPartnerOrgasmNext = false
					ReactedtoPartnerOrgasmThisSession = false
				endif
			endif
			PlayMoanonly()
		elseif femaleCloseToOrgasm() && mainFemaleEnjoyment > mainMaleEnjoyment && Utility.RandomFloat(0.0, 1.0) < chancetocommentwhenclosetoorgasm && (!IsFemdom() || (teasedClosetoorgasm && IsFemdom()))
			ASLPlayFemaleOrgasmHype()
		elseif ShouldPlayMaleOrgasmHype() && mainFemaleEnjoyment < mainMaleEnjoyment && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentWhenMaleCloseToOrgasm
			ASLPlayMaleClosetoOrgasmComments()
		elseif ReacttoFemaleOrgasmNext == true
			ASLHandleFemaleOrgasmReaction()
		elseif	ReacttoPartnerOrgasmNext == true
			ASLHandlePartnerOrgasmReaction()
		elseif IsSuckingoffOther() ;blowjob always first because muffled by cock
			PlayBlowjob()
		elseif IsGettingSuckedoff() ;same categories as giving, opposite direction.
			;Must stay next to its mirror: BuildFacts answers oral before the fingering
			;branches, so moving this below them makes category and facts disagree.
			PlayBlowjob()
		elseif IsRimming() && (!ASLcurrentlyintense || !IsgettingPenetrated()) ;Rimjob
			;rim-tagged scene and the PC's mouth is on the act (RIM/CUN/KIS label) -
			;same intense+penetrated fall-through rule as the cunnilingus branch
			PlayRimjob()
		elseif IsCunnilingus() && (!ASLcurrentlyintense || !IsgettingPenetrated()) ;Cunnilingus
			;intense + penetrated falls through to the penetration branches below (as it
			;always did); intense pure licking now voices the Licking Intense pool
			PlayCunnilingus()
		elseif IsgettingPenetrated() && IshugePP ; Huge pp Penetration
			PlayGettingFuckedbyHugePP()
		elseif IsGettingDoublePenetrated() ; double penetration
			PlayGettingFuckedDouble()
		elseif IsGettingInsertedBig() ; Fisting or huge objects
			PlayStimulatedHard()
		elseif ASLisBroken() && VoiceVariation == "B" && !ASLcurrentlyIntense ;broken idle chatter is a VarB-only pool
			PlayBrokenVarB()
		elseif IsCowgirl() ;cowgirl or femdom
			PlayCowgirl()
		elseif IsgettingPenetrated() ; Penetration
			PlayGettingFucked()
		elseif (IsGivingAnalPenetration() || IsGivingVaginalPenetration()) && LeadHasImplement() ;fucking others with penis
			;or strap-on. A label alone (imperfect tag data) sent a woman with neither
			;here with no implement fact; she falls to the stimulation branches instead.
			PlayFuckingOthers()
		elseif IsGettingTitfucked() || IsGettingHandjobbed() || IsGettingFootjobbed()
			;lead is being stroked / rubbed. Ahead of IsGettingStimulated() to match the
			;order BuildFacts uses, so category and facts describe the same act.
			PlayGettingStimulated()
		elseif IsGettingStimulated() ;Getting Stimulated like fingering but no penetration
			PlayGettingStimulated()
		elseif IsStimulatingOthers() ;Stimulating others with finger handjob footjob titfuck
			PlayStimulatingOthers()
		elseif IsEnding()
			PlayEnding()
		else
			;terminal case: IsLeadIN() requires all five labels at "LDI", so a stage
			;carrying any label no branch above asks about would otherwise match nothing
			;and play silence for its whole duration. Costs a generic line instead.
			PlayLeadIn()
		endif


		nextUpdateInterval = NextUpdateInterval()
	endif

	if actorWithSceneTrackerSpell == mainMaleActor
		nextUpdateInterval = 1.1
	endif

	RegisterForSingleUpdate(nextUpdateInterval)

EndEvent

bool TrackerRemoved = false
Function RemoveTracker()

	if TrackerRemoved ;re-entry guard: OnSceneEnd and the OnUpdate end-check can both call this
		return
	endif
	TrackerRemoved = true
;BUGFIX: this used to unset the wrong key ("Scenario"), so the
	;HentaiScenario expressions-sync value leaked past scene end and into saves
	SLOVE_Utils.ClearHentaiScenario()
	;stop the update loop first so nothing re-enters teardown during the grace wait
	UnregisterForUpdate()
	;silence stragglers on the ambient/mundane groups immediately, but do NOT duck
	;the *_high groups: a climax cry (orgasm lines play at priority>1 on *_high) is
	;usually starting right now, on the same stage that ends the scene. Ducking it
	;here (as this code used to) is why the Orgasm folder seemed to "never play".
	;Let it ring out at full volume for a short grace, then stop it.
	AudioUtil.DuckGroup("pc_low")
	AudioUtil.DuckGroup("partner_low")
	AudioUtil.StopGroup("pc_low")
	AudioUtil.StopGroup("partner_low")
	ASLRemoveOrgasmSSquirt()
	ASLRemoveThickCumleak()
	ASLRemoveCumPool()
	SLOVE_Utils.SetHandlingMaleOrgasm(MainFemaleActor, false)
	SLOVE_Utils.SetOrgasming(MainFemaleActor, false)
	;grace: let the in-flight climax cry finish before cutting the *_high groups.
	;A full orgasm line (e.g. a Karryn-style spoken climax) runs several seconds; a
	;2s grace cut it off midway, so this is 6s. The scene is already over, so the
	;only cost of the longer window is holding the tracker spell a bit longer.
	Utility.Wait(6.0)
	AudioUtil.StopGroup("pc_high")
	AudioUtil.StopGroup("pc_orgasm")
	AudioUtil.StopGroup("partner_high")
	;brief extra silence window for any last straggler, then restore + remove
	Utility.Wait(2.0)
	AudioUtil.UnduckGroup("pc_low")
	AudioUtil.UnduckGroup("partner_low")
	;Do this very last, but make sure to do it (it's what actually removes the tracker).
	;Unless the next scene started during the two waits above: its Director has put
	;a fresh copy of this spell on the actor in place of ours, and removing "our"
	;spell now would take the new scene's voice
	if !MasterScript.PCInSex()
		actorWithSceneTrackerSpell.RemoveSpell(SceneTrackerSpell)
	endif

EndFunction



;Where the partner's climax landed IN HER, for the Came-In remarks: 1 mouth,
;2 vagina, 3 anus, 0 nowhere. Only her receiving side counts - she is sucking
;him, or he is inside her - and only for a partner with something to spill
;(HasCock: a man, a male creature, a schlonged futa). CurrentPenetrationLvl()
;cannot serve here: it answers the same code for both directions (a lead being
;sucked reads 1 like a lead sucking), which is how a woman climaxing on a futa
;lead's cock used to draw "my mouth is flooded". Same ladder as
;CurrentPenetrationLvl() otherwise - anal before vaginal so a DP (both labels
;true) keeps its answer, and the ending fallbacks mirror its receiver-only
;Previously* rungs for a climax that lands on the ending transition.
Int Function CameInHole(Actor a_orgasmer)
	if !HasCock(a_orgasmer) || IsStimulatingOthers()
		return 0
	elseif IsGettingAnallyPenetrated()
		return 3
	elseif IsGettingVaginallyPenetrated()
		return 2
	elseif IsSuckingoffOther()
		return 1
	elseif IsEnding() && PreviouslyIsSuckingoffOther()
		return 1
	elseif IsEnding() && PreviouslyIsGettingAnallyPenetrated()
		return 3
	elseif IsEnding() && PreviouslyIsGettingVaginallyPenetrated()
		return 2
	endif
	return 0
EndFunction

Function RecordPartnerOrgasm(Actor a_orgasmer)
	;Ordering of some these statements matter because some depend on the others...

	if IsgettingPenetrated()
		CameInsideCount = CameInsideCount + 1
	endif

	locationOfLastPartnerOrgasm = CameInHole(a_orgasmer)


	partnerOrgasmCount += 1
	timeOfLastPartnerOrgasm = MasterScript.GetTimeTotal()

EndFunction

;called when her climax starts. timeOfFemaleOrgasmStart stays there (EndingClimaxFacts);
;OnActorOrgasm stamps timeOfLastRecordedFemaleOrgasm again after her cry (8 s guard)
Function RecordFemaleOrgasm()
	femaleRecordedOrgasmCount += 1
	timeOfLastRecordedFemaleOrgasm = MasterScript.GetTimeTotal()
	timeOfFemaleOrgasmStart = timeOfLastRecordedFemaleOrgasm

EndFunction

Int Function GetActorEnjoyment(Actor actorInQuestion)
	If actorInQuestion == None
		Return -1
	Else
		Return MasterScript.GetEnjoyment(actorInQuestion)
	EndIf
EndFunction

;--- Variation-D fact emission -------------------------------------------------
;Facts describe the scene from the SPEAKER's perspective and ride along on every
;voice line (PlaySound -> Director.PlaySound -> AudioUtil.PlayTagged). They are
;INERT for packs without tagged pools - the untagged floor plays exactly as
;before - so there is no variation gate and vA/vB packs are unaffected. Tokens
;come from the [tags] vocabulary in SLO VE's base AudioUtil.toml (see
;SLOVE Packs\Variation-D-Tagged-Voicepack-Spec.md).
String Function BuildFacts(Actor speaker, String extraFacts = "", String actDir = "", String actPlace = "", String actImp = "")
	String f = extraFacts
	;intensity - the scene-wide beat
	if ASLcurrentlyIntense
		f += " intense"
	else
		f += " soft"
	endif
	bool lead = (speaker == mainFemaleActor)
	;cached once: FemaleIsVictim() calls ASLisBroken() itself, so the mood branches
	;below would otherwise ask the same externals two or three times per line
	bool broken = ASLisBroken()
	bool fVictim = FemaleIsVictim()
	;IsFemdom() spelled out so PartnerLeadsScene() is asked once, not twice - and
	;not at all for a victim or broken lead, whose mood is settled before it matters
	bool pLeads = !fVictim && !broken && PartnerLeadsScene()
	bool femdom = !fVictim && IsFemdomScene() && !pLeads
	;mood - the speaker's stance. dom/sub mirror between the lead and her partner:
	;whoever leads a dominant-female scene is "dom", the other side of it "sub"
	if lead
		if broken
			f += " broken"
		elseif fVictim
			f += " victim"
		elseif femdom
			f += " dom"
		elseif pLeads
			f += " sub" ;he rides her, or the Femdom tag is the partner's
		else
			f += " neutral"
		endif
	elseif speaker == mainMaleActor && MaleIsVictim()
		f += " victim"
	elseif fVictim || broken
		f += " dom" ;the lead is coerced - her partner runs the scene
	elseif femdom
		f += " sub"
	elseif pLeads && speaker == mainMaleActor
		f += " dom"
	else
		f += " neutral"
	endif
	;direction + place + implement - the speaker's side of the act. Shared with the
	;female-partner dispatch (PlayFemalePartnerComments) via ResolveSpeakerAct, so
	;the folder choice and the fact string can never drift apart.
	;always pass a real array - the VM logs a "received NONE to non-object
	;argument" warning on every call that lets an array parameter fall back to
	;its None default (one per voice line in Papyrus.0.log). A non-lead speaker
	;with no explicit act gets a real reading (the overlay's exact
	;precondition); everyone else gets empty = no measurement.
	float[] snap = PapyrusUtil.FloatArray(0)
	if speaker != mainFemaleActor && actDir == "" && actPlace == ""
		snap = SLOVE_PPA.Read(speaker)
	endif
	String[] act = ResolveSpeakerAct(speaker, actDir, actPlace, actImp, snap)
	if act[0] != ""
		f += " " + act[0]
	endif
	if act[1] != ""
		f += " " + act[1]
	endif
	if act[2] != ""
		f += " " + act[2]
	endif
	;partner - who is on the other side of the SPEAKER's line: the lead's opposite
	;number for her lines, the lead herself for everyone else's. Same function both
	;ways, so a futa lead reads as "futa" from either side instead of "man" to him
	;and "futa" to herself.
	if lead
		f += PartnerFacts(mainMaleActor)
	else
		f += PartnerFacts(mainFemaleActor)
	endif
	return f
EndFunction

;The speaker's side of the act for one line: [0] = direction (giv/rcv/""),
;[1] = place, [2] = implement. Extracted verbatim from BuildFacts so the
;female-partner dispatch and the fact string read the same labels, the same PPA
;override, and the same partner inversion - one derivation, two consumers.
;Direction + place + implement are read off the lead-female labels. Those labels
;describe the lead and her opposite number (mainMaleActor - which is the
;creature in a creature scene) and NOBODY else: a third speaker, e.g. a second
;female NPC crying out on her own, gets no act facts at all, because inverting
;the lead's direction would state something about her we never measured.
String[] Function ResolveSpeakerAct(Actor speaker, String actDir = "", String actPlace = "", String actImp = "", float[] ppaSnap = None)
	bool lead = (speaker == mainFemaleActor)
	String dir = ""
	String place = ""
	String imp = ""
	if !lead && speaker != mainMaleActor
		;bystander: mood + intensity + partner only
	elseif actDir != "" || actPlace != ""
		;the line names its own act. Needed wherever two run at once: in a spitroast
		;the labels say SVP *and* SBJ, in a DP they name both holes, and one fact per
		;axis means guessing wrong mutes the pool that was actually right. Authored
		;from the lead's perspective, like the labels themselves.
		dir = actDir
		place = actPlace
		if actImp != ""
			;the line names its implement too. dir+place alone cannot separate a blowjob
			;from a licking/rimming line - both are "giv oral" - and the label test that
			;could is wrong for a caller whose labels have moved on since it snapshotted
			;the act (the cum-remark beats). "none" = nothing penetrates.
			if actImp != "none"
				imp = actImp
			endif
		elseif dir == "rcv" && place == "oral"
			imp = LeadImplement() ;someone's mouth is on HER - the implement is hers
		else
			imp = PartnerImplement()
		endif
	elseif IsGettingDoublePenetrated()
		;two holes at once. One fact per axis means this cannot be anal+vaginal, so
		;the vocabulary carries "dp" for exactly this - stated rather than left
		;blank as it used to be ("two holes have no single answer"). PPA's Both
		;site lands on the same token.
		dir = "rcv"
		place = "dp"
		imp = PartnerImplement()
	elseif IsGettingAnallyPenetrated()
		dir = "rcv"
		place = "anal"
		imp = PartnerImplement()
	elseif IsGettingVaginallyPenetrated()
		dir = "rcv"
		place = "vaginal"
		imp = PartnerImplement()
	elseif IsSuckingoffOther()
		dir = "giv"
		place = "oral"
		imp = PartnerImplement()
	elseif IsCunnilingus() || IsRimming()
		dir = "giv"
		place = "oral" ;no implement - her mouth is on nothing that penetrates
	elseif IsGettingSuckedoff()
		dir = "rcv"
		place = "oral"
		imp = LeadImplement()
	elseif IsGivingAnalPenetration()
		dir = "giv"
		place = "anal"
		imp = LeadImplement()
	elseif IsGivingVaginalPenetration()
		dir = "giv"
		place = "vaginal"
		imp = LeadImplement()
	;--- receiving side. Order mirrors the dispatch chain: giving penetration
	;outranks being serviced there, so it must here too, or the folder and the
	;tags describe different acts. Implement is the lead's own.
	elseif IsGettingTitfucked()
		dir = "rcv"
		place = "chest"
		imp = LeadImplement()
	elseif IsGettingHandjobbed()
		dir = "rcv"
		place = "hand"
		imp = LeadImplement()
	elseif IsGettingFootjobbed()
		dir = "rcv"
		place = "feet"
		imp = LeadImplement()
	elseif IsGettingStimulated()
		dir = "rcv"
	elseif isTitfuckOthers
		dir = "giv"
		place = "chest"
		imp = PartnerImplement(false) ;nothing penetrates - do not guess a strapon
	elseif isHandjobOthers
		dir = "giv"
		place = "hand"
		imp = PartnerImplement(false)
	elseif IsFootjobOthers
		dir = "giv"
		place = "feet"
		imp = PartnerImplement(false)
	endif
	;PPA outranks the label chain above whenever it can name the hole. Its own
	;in-scene redirect menu rewrites the site, while the SexLab labels this chain
	;reads stay fixed for the animation - which is exactly the report that brought
	;this in ("I switched hole in PPA's menu and the facts still said the original
	;position"). Only for a line that states an act at all, and never against an
	;explicit actPlace: that is the CALL SITE naming its own act (a climax-in-mouth
	;line), not a label guess for PPA to correct.
	if dir != "" && actPlace == ""
		place = PPAPlace(place, dir)
	endif
	if dir != ""
		;a partner line inverts the direction: her rcv is his giv
		if !lead
			if dir == "rcv"
				dir = "giv"
			else
				dir = "rcv"
			endif
		endif
	endif
	;PPA per-actor overlay for NON-LEAD speakers: their OWN reading outranks
	;anything inferred from the lead's labels, because PPA is the only source
	;that measures a third actor at all - which dissolves the "we never measured
	;her" rule above whenever it is connected. Site first (the physical hint): a
	;site names the hole on THIS actor, so Mouth means a penis in THEIR mouth -
	;they are the one giving oral; these semantics hold for either sex. Then,
	;with no site and no label act, PPA's classification bits (same tier as the
	;labels, but per-receiver) can still name a foreplay act - that mapping IS
	;gendered (a boob/hand/foot act is given by the woman, received by the man),
	;so it only applies to a human female. Never against an explicit call-site
	;act - the same rule PPAPlace states above. The lead is untouched: her act
	;already runs through PPAPlace inside the label chain.
	;ppaSnap is the caller's job (BuildFacts and the NPC dispatch both supply it)
	;- None or empty means a straggler call site, and the overlay just stays out.
	;Tested by truthiness: a Papyrus array compared against None logs "Cannot cast
	;from None to Float[]" at run time and answers garbage, so the overlay never
	;reliably ran (one such error per partner/creature line in Papyrus.0.log).
	if !lead && actDir == "" && actPlace == "" && ppaSnap
		int ownSite = SLOVE_PPA.SiteOf(ppaSnap)
		if ownSite == 1
			dir = "giv" ;a penis in THEIR mouth - this speaker is the one giving oral
			place = "oral"
			imp = NpcImplementFor(speaker)
		elseif ownSite == 2 || ownSite == 3
			String ownHole = "anal"
			if ownSite == 3
				ownHole = "vaginal"
			endif
			;the two-read rule PPAPlace applies, for the same reason: the site can
			;flicker between the anus and the vagina for a frame. Only the lead's
			;partner has a hole from the labels to contradict (bystanders get none),
			;and PPAPlace has just debounced that very reading on his behalf when the
			;lead gives, so a raw read here must not undo it. A hole that agrees, or
			;a speaker with no hole from the labels, takes the site at once.
			bool holdLabel = false
			if place == "anal" || place == "vaginal"
				holdLabel = place != ownHole && PPAPrevPlaceOwn != ownHole
				PPAPrevPlaceOwn = ownHole
			endif
			if !holdLabel
				dir = "rcv"
				place = ownHole
				imp = NpcImplementFor(speaker)
			endif
		elseif ownSite == 4
			dir = "rcv"
			place = "dp"
			imp = NpcImplementFor(speaker)
		elseif ownSite >= 5 && ownSite <= 7
			dir = "giv" ;their hands on a penis - a handjob, whoever gives it
			place = "hand"
			imp = NpcImplementFor(speaker)
		elseif dir == "" && MasterScript.GetGender(speaker) == 1
			int npcCtx = SLOVE_PPA.CtxOf(ppaSnap)
			if Math.LogicalAnd(npcCtx, 128) == 128
				dir = "giv"
				place = "chest" ;nothing penetrates in these - no implement guess
			elseif Math.LogicalAnd(npcCtx, 256) == 256
				dir = "giv"
				place = "hand"
			elseif Math.LogicalAnd(npcCtx, 512) == 512
				dir = "giv"
				place = "feet"
			endif
		endif
	endif
	String[] act = new String[3]
	act[0] = dir
	act[1] = place
	act[2] = imp
	return act
EndFunction

;SAVE-COMPAT ONLY: uncalled since 0.7.10 (SLOVE.dll's own bridge always has the
;site); kept byte-identical for saves holding this effect, which may hold a stack
;inside it. What it did:
;AudioUtil exposes PPA's penetration site from API v9 (0.9.21). Probed once and
;cached tri-state, exactly like Director's tagged-playback probe: on an older
;AudioUtil the native cannot bind and would take every voice line down with it,
;so the label chain simply stays authoritative there.
int audioUtilSiteAPI

Bool Function PPASiteAvailable()
	if audioUtilSiteAPI == 0
		if AudioUtil.GetAPIVersion() >= 9
			audioUtilSiteAPI = 1
		else
			audioUtilSiteAPI = -1
			SLOVE_Log.WriteLog("SLO VE Voice : AudioUtil API v" + AudioUtil.GetAPIVersion() + " predates the PPA penetration site (v9 / 0.9.21) - place facts come from the animation labels alone", 0)
		endif
	endif
	return audioUtilSiteAPI == 1
EndFunction

;The place fact. PPA is asked FIRST for every act, whatever the labels said, and
;the labels are the fallback for when it has no usable answer:
;  * Mouth/Anus/Vagina -> oral/anal/vaginal, and the three hand sites -> "hand"
;    (PPA's site names where the PENIS is, so a hand site is a handjob).
;  * Both (4) -> "dp", the place token that names two venues at once (one fact
;    per axis, so a DP cannot be anal+vaginal). The label chain emits the same
;    token, so a DP is stated with or without PPA.
;  * None (0) is the only fall-back to the labels: nothing measured.
;  * every label place is overridable, "chest" and "feet" included. PPA cannot
;    CONFIRM those two (its enum has no breast or foot value), so for them this
;    is override-or-nothing by construction. Known trade, accepted deliberately:
;    place is one fact per axis, so overruling a titfuck's "chest" with
;    "vaginal" leaves the dispatched category and the facts describing different
;    acts, and in a group scene that penetration may be a THIRD actor's, which
;    our lead-vs-partner place was never about. If that reads wrong in play, the
;    narrow fix is a GetDepth() > 0 gate here rather than restoring a whitelist.
;  * a DP now states "dp" from either source, where the axis used to go out
;    blank entirely.
;Perspective matters: `place` is still lead-perspective at the call site (the
;partner inversion happens after), so the hole belongs to the LEAD on a
;receiving act and to her opposite number on a giving one. Asking the other
;actor would report the wrong body. Note PPA's selfInteraction site is NOT used
;here - per its docs that one is self-penetration, a different act entirely.
;The site field's liveness is not something PPA's docs state outright (see
;AudioUtil docs/ppa-api-assumptions.md section 6) - hence the narrow blast
;radius: when PPA says nothing useful, every line behaves exactly as before.
;a_peek answers without advancing the two-read rule below. A line reads the hole
;twice - once to pick its category (PenetrationHoleLvl), once for its place fact -
;and when both reads advanced the rule, the first counted as the "previous" read of
;the second: the category got the label's hole and the fact got PPA's, on exactly
;the line where they first disagreed. Only the fact read advances it now, so the
;rule counts LINES and both reads of one line answer alike.
String Function PPAPlace(String labelPlace, String dir, Bool a_peek = false)
	if !SLOVE_PPA.IsConnected()
		return labelPlace
	endif
	Actor receiver = mainFemaleActor
	if dir == "giv"
		receiver = mainMaleActor
	endif
	if receiver == None
		return labelPlace
	endif
	int site = SLOVE_PPA.GetPenetrationSite(receiver)
	String ppaPlace = ""
	if site == 1        ;Mouth
		ppaPlace = "oral"
	elseif site == 2    ;Anus
		ppaPlace = "anal"
	elseif site == 3    ;Vagina
		ppaPlace = "vaginal"
	elseif site >= 5 && site <= 7   ;HandL / HandR / Hands
		;PPA's site names where the PENIS is (the struct carries penisSize), so a
		;hand site is a handjob - the same thing our "hand" token means.
		ppaPlace = "hand"
	elseif site == 4    ;Both - a DP
		ppaPlace = "dp"
	endif
	if ppaPlace == ""
		;site 0 None: nothing measured, so the labels have it
		return labelPlace
	endif
	;a PPA hole that CONTRADICTS a tagged hole needs two consecutive reads agreeing
	;before it wins - the same two-sample rule the Director's physics overlay applies.
	;The site is per-frame data that can flicker between the anus and the vagina, and
	;one flicker used to flip a line's place fact on an anal-tagged stage. The redirect
	;menu this override exists for is a lasting change, so it lands on the next line
	;(a "read" here is a line's fact read - see a_peek above).
	;A site that agrees with the label, or a label with no hole, wins at once.
	bool contradicts = (labelPlace == "anal" || labelPlace == "vaginal") && (ppaPlace == "anal" || ppaPlace == "vaginal") && ppaPlace != labelPlace
	if dir == "giv"
		if contradicts && PPAPrevPlaceGiv != ppaPlace
			if !a_peek
				PPAPrevPlaceGiv = ppaPlace
			endif
			return labelPlace
		endif
		if !a_peek
			PPAPrevPlaceGiv = ppaPlace
		endif
	else
		if contradicts && PPAPrevPlaceRcv != ppaPlace
			if !a_peek
				PPAPrevPlaceRcv = ppaPlace
			endif
			return labelPlace
		endif
		if !a_peek
			PPAPrevPlaceRcv = ppaPlace
		endif
	endif
	return ppaPlace
EndFunction

;PPA readings live in SLOVE_PPA (shared with SLOVE_NpcScene - this used to be
;the third copy of the same reader). Read ONCE per line and passed down; never
;poll in a tight loop (PPA's author warns about VM lock contention).

;Her own measured depth picks the pool when PPA has a number; the scene-wide
;flag (which tracks the PC's beat, not hers) is only the fallback. Depth is
;PPA's one PHYSICAL signal - context and site are classification and hint tiers
;- and its working range is roughly 2 (shallow) to 10 (deep), so the
;voice.npcdepthintense default of 6 splits that range; 0 disables the overlay.
Bool Function NpcIntense(float[] snap)
	float depth = SLOVE_PPA.DepthOf(snap)
	if npcdepthintense > 0.0 && depth > 0.0
		return depth >= npcdepthintense
	endif
	return ASLCurrentlyintense
EndFunction

;What is on/in a female NPC, for the fact string: the partner's opposite number
;is the LEAD, so her implement is the lead's; a bystander's penetrator is
;unmeasured - PPA names the hole, never who is in it - so no guess.
String Function NpcImplementFor(Actor speaker)
	if speaker == mainMaleActor
		return LeadImplement()
	endif
	return ""
EndFunction

;partner-axis fact for the actor on the other side of a line: " man", " woman",
;" futa", " creature canine", or "" when there is no partner. ANATOMY ONLY - the
;implement is a property of the act (LeadImplement / PartnerImplement), not of
;whoever happens to be standing there: a male partner being licked contributes
;no "cock" fact.
String Function PartnerFacts(Actor partner)
	if partner == None
		return ""
	endif
	if Sexlab.GetGender(partner) > 1
		String bk = BeastkindFor(partner)
		if bk != ""
			return " creature " + bk
		endif
		return " creature"
	elseif MasterScript.IsMale(partner)
		return " man"
	elseif hasSchlong(partner)
		return " futa"
	endif
	return " woman"
EndFunction

;True for anyone with a penis of their own: a male, a MALE creature, or a
;schlonged futa. SexLab genders run 0 male / 1 female / 2 male creature /
;3 female creature, so the even ones are the males - a plain "> 1" creature test
;would hand a female creature a cock. HasSchlong itself rejects creatures.
Bool Function HasCock(Actor a)
	if a == None
		return false
	endif
	return (Sexlab.GetGender(a) % 2) == 0 || hasSchlong(a)
EndFunction

;direction of the current oral act: she gives when her mouth is on him, receives
;when someone is on her. The cum-in-mouth lines know their PLACE for certain even
;in a spitroast, but not their direction - CurrentPenetrationLvl() == 1 covers
;both IsSuckingoffOther() and IsGettingSuckedoff().
String Function OralDir()
	if IsSuckingoffOther()
		return "giv"
	endif
	return "rcv"
EndFunction

;implement when the LEAD is the one penetrating: her own if she has one,
;otherwise she is wearing it.
String Function LeadImplement()
	;her own implement: a schlong, the strap-on the framework equipped on her, or
	;nothing. It used to answer "strapon" for any lead without a schlong, which made
	;a licked woman's line say "rcv strapon oral" - a strap-on she never wore. Absent
	;is the safe degrade (the pool just loses its implement axis). Cached per scene:
	;the answer cannot change mid-scene and the label predicates ask on every pass.
	if LeadImplementCache == "?"
		if hasSchlong(mainFemaleActor)
			LeadImplementCache = "cock"
		elseif MasterScript.IsUsingStrapon(mainFemaleActor)
			LeadImplementCache = "strapon"
		else
			LeadImplementCache = ""
		endif
	endif
	return LeadImplementCache
EndFunction

;implement when the act runs on the PARTNER's anatomy; "" when he hasn't got one
;(a female partner in a cunnilingus or tribbing scene).
;
;a_inferStrapon: mainMaleActor is only "the lead's opposite number", not
;necessarily male - the fallback in SetUpActors assigns whichever actor is not
;the lead, so an F/F partner lands here with HasCock() false. In a PENETRATIVE
;act that safely implies a strapon (something is inside her). In a non-
;penetrative one - titfuck, handjob, footjob - nothing penetrates and we cannot
;see whether she is wearing anything, so those callers pass false and we emit no
;implement fact at all. Absent is the safe degrade: pools that do not constrain
;on the axis still qualify, where a wrong "strapon" would hand the line to a
;strapon pool outright.
String Function PartnerImplement(Bool a_inferStrapon = true)
	if mainMaleActor == None
		return ""
	elseif HasCock(mainMaleActor)
		return "cock"
	elseif !a_inferStrapon
		return ""
	elseif Sexlab.GetGender(mainMaleActor) > 1
		;a FEMALE creature (gender 3 - males pass HasCock above) wears no gear, so
		;the F/F strapon inference must not apply; absent is the safe degrade here too
		return ""
	endif
	;a female-bodied human partner: the strap-on the framework equipped on her, if
	;any - asked, not assumed (an F/F penetration scene with strap-ons disabled has
	;nothing to name). Cached per scene like LeadImplement.
	if PartnerStraponCache == 0
		if MasterScript.IsUsingStrapon(mainMaleActor)
			PartnerStraponCache = 1
		else
			PartnerStraponCache = -1
		endif
	endif
	if PartnerStraponCache == 1
		return "strapon"
	endif
	return ""
EndFunction
;per-actor beastkind cache (see BeastkindFor)
Actor cachedBeastkindActor
String cachedBeastkind

String Function CacheBeastkind(Actor a, String kind)
	cachedBeastkindActor = a
	cachedBeastkind = kind
	return kind
EndFunction

;coarse beast family from the race display name (the codebase's established
;race-matching pattern, cf. IshugePP). "" = no family fact (bare creature).
;Order matters: Werewolf before Wolf, Dragon Priest (undead) before Dragon.
String Function BeastkindFor(Actor a)
	;the race cannot change mid-scene, and the walk below is up to 26 StringUtil
	;externals - cache it per actor rather than paying that on every voice line
	if a == cachedBeastkindActor
		return cachedBeastkind
	endif
	String r = a.GetRace().GetName()
	if StringUtil.Find(r, "Werewolf") > -1 || StringUtil.Find(r, "Werebear") > -1
		return CacheBeastkind(a, "werebeast")
	elseif StringUtil.Find(r, "Draugr") > -1 || StringUtil.Find(r, "Skeleton") > -1 || StringUtil.Find(r, "Priest") > -1
		return CacheBeastkind(a, "undead")
	elseif StringUtil.Find(r, "Dragon") > -1
		return CacheBeastkind(a, "dragon")
	elseif StringUtil.Find(r, "Wolf") > -1 || StringUtil.Find(r, "Dog") > -1 || StringUtil.Find(r, "Hound") > -1 || StringUtil.Find(r, "Fox") > -1
		return CacheBeastkind(a, "canine")
	elseif StringUtil.Find(r, "Sabre") > -1 || StringUtil.Find(r, "Cat") > -1
		return CacheBeastkind(a, "feline")
	elseif StringUtil.Find(r, "Horse") > -1
		return CacheBeastkind(a, "equine")
	elseif StringUtil.Find(r, "Troll") > -1
		return CacheBeastkind(a, "troll")
	elseif StringUtil.Find(r, "Giant") > -1
		return CacheBeastkind(a, "giant")
	elseif StringUtil.Find(r, "Falmer") > -1
		return CacheBeastkind(a, "falmer")
	elseif StringUtil.Find(r, "Riekling") > -1
		return CacheBeastkind(a, "riekling")
	elseif StringUtil.Find(r, "Dwarven") > -1 || StringUtil.Find(r, "Centurion") > -1
		return CacheBeastkind(a, "automaton") ;before Spider: a Dwarven Spider is a machine
	elseif StringUtil.Find(r, "Spider") > -1
		return CacheBeastkind(a, "spider")
	elseif StringUtil.Find(r, "Chaurus") > -1
		return CacheBeastkind(a, "chaurus")
	elseif StringUtil.Find(r, "Dremora") > -1 || StringUtil.Find(r, "Atronach") > -1 || StringUtil.Find(r, "Lurker") > -1 || StringUtil.Find(r, "Seeker") > -1 || StringUtil.Find(r, "Daedroth") > -1
		return CacheBeastkind(a, "daedra")
	endif
	return CacheBeastkind(a, "")
EndFunction


;--------------------------- menu freeze ------------------------------------
Function PlaySound(String theSound, Actor actorMakingSound, Int soundPriority = 0, Bool waitForCompletion = True , string debugtext = "None" , Bool SkipWait = false , Actor voiceActor = None , Bool forceFemaleVoice = false , String extraFacts = "" , String actDir = "" , String actPlace = "" , String actImp = "")

	String soundToPlay = thesound

	If soundToPlay == ""
		SLOVE_Utils.WritetoErrorlogs("SLOVE","Sound Name :" + debugtext + " is None")
		Return
	EndIf

	;SLO VE: male-only boundary - replaces the FakeFemaleVoice alias hack. When the
	;PC resolves to a male voice pack, female categories are remapped to their male
	;counterparts here (male categories pass through the map unchanged). A genuine
	;female NPC line (forceFemaleVoice) is exempt - she stays female even in a male-PC
	;scene, where maleOnlyScene is set for the PC's own remap.
	if maleOnlyScene && !forceFemaleVoice
		soundToPlay = SLOVE_VoiceCategories.MaleOnlyRemap(soundToPlay)
	endif

	;AudioUtil resolves the voice slot from the actor it is handed. Male lines are
	;routed through the female branch on purpose (actorMakingSound = mainFemaleActor,
	;the shipped gating/expression behavior), so voiceActor carries whose voice
	;folders the category resolves against when that differs from the routing actor
	Actor audioActor = voiceActor
	if audioActor == None
		audioActor = actorMakingSound
	endif

	;necro / faint / sleep / unconscious: the passive TARGET makes no sound of their own.
	;Target = the main female moaner OR any actor SexLab flags as the victim - so it
	;covers an NPC target of either sex, not just the PC/main female. Skip the line
	;entirely (not just duck it): no PlayVoice means AudioUtil never drives the mouth,
	;so lipsync stays silent and the expression engine can hold the dead face (closed
	;eyes / slack jaw) instead of yielding the jaw to a playing clip. The aggressor is
	;dominant (not the victim) and is voiced as a different audioActor, so they play on.
	;NecroTargetByPosition covers the FunnyBizness-style necro scene that flags NO SexLab
	;submissive at all (the victim flag then reads false for the corpse) - it falls back to
	;Hentairim's position-0 rule, but only when nothing is flagged.
	if (audioActor == mainFemaleActor || MasterScript.IsSubmissive(audioActor) || NecroTargetByPosition(audioActor)) && IsUnconcious()
		Printdebug("Voice + lipsync suppressed (unconscious target) : " + debugtext)
		Return
	endif

	;external mute (SLOVE_Mute_Stage / SLOVE_Mute_Scene, see SLOVE_Utils): another mod
	;has taken this actor's voice for the stage or the scene - it is playing their
	;sounds itself. Skip the line the same way as above (no PlayVoice, so no lipsync
	;either). Per actor: everyone else in the scene keeps talking.
	if SLOVE_Utils.MuteLevel(audioActor, ThreadID) > 0
		Printdebug("Voice + lipsync suppressed (muted by '" + SLOVE_Utils.MutedBy(audioActor) + "') : " + debugtext)
		Return
	endif

	;Variation-B remap: a Variation-B pack stores its lines under the partitioned
	;scene-label folders (victim/broken/femdom/...), which is exactly the debugtext
	;passed at each call site - not the collapsed A-category name in soundToPlay.
	;When the acting voice slot is Variation B AND the pack actually ships a folder
	;for that scene label, play it; otherwise keep the A-name (it resolves/falls
	;back normally). This is the SLO VE equivalent of Hentairim's per-pack ESP
	;property remap, without a static table - the debugtext already carries the
	;B-folder name, and CategoryExists gates out labels the pack doesn't provide.
	;VarB remap is PER-ACTOR: gate on the AUDIO actor's own slot variation, not the
	;PC's (VoiceVariation tracks the PC). For a PC line audioActor == playerCharacter,
	;so this reduces to the old VoiceVariation == "B" fast-path (unchanged). A
	;secondary NPC line (voiceActor / forceFemaleVoice) now also gets her own
	;B-folder audio when HER slot is Variation B - SLOVE_Utils.VarBCategory validates
	;the slot (the NPC-scene driver asks the same helper).
	if (VoiceVariation == "B" || audioActor != playerCharacter) && debugtext != "None"
		soundToPlay = SLOVE_Utils.VarBCategory(audioActor, soundToPlay, debugtext)
	endif

	;per-speaker exclusivity channel: AudioUtil natively stops the channel's
	;previous occupant, so two lines from the SAME speaker can never overlay
	;(priority>1 bypasses the counter gates by design, and the orgasm events run
	;on their own threads - both slipped past the counters and stacked lines).
	;Different speakers keep their own channels and still overlap deliberately
	;(male comments over the PC's moans, group chatter between males).
	String voiceChannel = SLOVE_Utils.VoiceChannel(audioActor) ;"slove_pc" / "slove_np<FormID>"
	;Orgasm cries (soundPriority 3) get their OWN exclusivity lane, separate from the
	;moan/comment channel above. The shared channel plus AudioUtil's priority-blind guard
	;let a mundane priority-1 moan occupy the channel and drop the climax cry (and
	;voice_no_interrupt only flipped which line lost) - the multi-orgasm cutout. With a
	;dedicated lane the cry and the moans never contend; back-to-back cries still replace
	;on their own lane (desired - no two overlapping orgasms).
	if soundPriority >= 3
		voiceChannel = voiceChannel + "_orgasm"
	endif
	If TrackerRemoved ;scene is over - don't start queued voice lines
		Printdebug("Voice line skipped (scene ended / tracker removed) : " + debugtext)
		Return
	EndIf
	;same hold as the OnUpdate gate, for the lines that don't come from it: the
	;orgasm-reaction threads, the male/female/creature ambience cadences, and any
	;call whose own wait spanned the menu opening.
	If SLOVE_Utils.GamePaused()
		Printdebug("Voice line skipped (game frozen behind a menu) : " + debugtext)
		Return
	EndIf
	; male or other playing sound
	if actorMakingSound != mainFemaleActor && (currentlyPlayingSoundCountMale == 0 || soundpriority > 1) ;others playing sound.
		Printdebug("Non PC Playing voice : " + debugtext + " (folder " + soundToPlay + ")")
		currentlyPlayingSoundCountMale = currentlyPlayingSoundCountMale + 1

		;lower down voice of female moan when male says something


		if !TrackerRemoved
			String partnerGroup = "partner_low"
			if soundPriority > 1
				partnerGroup = "partner_high"
			endif
			;Variation-D facts for this line, from the audio actor's perspective (see
			;BuildFacts). Built HERE, past every drop gate: a line the busy counters or
			;the scene-end check throw away must not pay for a dozen externals first.
			;Logged alongside the category: it is the only way a pack author can see
			;which axes a given beat actually varies, rather than guessing from docs.
			String npcFacts = BuildFacts(audioActor, extraFacts, actDir, actPlace, actImp)
			Printdebug("Non PC voice facts : " + debugtext + " (folder " + soundToPlay + ") [" + npcFacts + "]")
			MasterScript.PlaySound(soundToPlay, audioActor, waitForCompletion, partnerGroup, voiceChannel, npcFacts)
		endif

		currentlyPlayingSoundCountMale = currentlyPlayingSoundCountMale - 1



		;female playing sound
	elseif actorMakingSound == mainFemaleActor && (currentlyPlayingSoundCount == 0 || soundpriority > 1)	 ;Female play sound
		Printdebug("PC Playing voice : " + debugtext + " (folder " + soundToPlay + ")")
		ChangePCExpressions(debugtext)

		currentlyPlayingSoundCount = currentlyPlayingSoundCount + 1

		if SoundPriority <= 1 && soundToPlay != PreviousSound && SkipWait == false
			if ASLcurrentlyIntense
				utility.wait(utility.randomint(0,1))
			else
				utility.wait(utility.randomint(1,2))
			endif
		endif
		;track previous sound
		PreviousSound = soundToPlay

		;climax handling on the player's lanes. This used to duck pc_low to silence for
		;EVERY priority-3 line, so the partner's cry (the DefaultMaleOrgasm call, routed through
		;this branch with his voice)
		;and her own reactions to it muted whatever she was in the middle of saying: "the
		;partner's orgasm cuts off the player's line". Now only her OWN climax cry takes
		;the lane (a climax interrupts speech); a reaction of hers (surprised, knee-jerk,
		;a mouthful) waits for her line to end, within reason, and is skipped when it
		;does not. His cry is on his own lane and simply overlaps, as other speakers do.
		bool laneFree = true
		if soundPriority > 2 && audioActor == mainFemaleActor
			if theSound == "Orgasm"
				AudioUtil.DuckGroup("pc_low")
			else
				laneFree = SLOVE_Utils.WaitForLane(mainFemaleActor, 4.0)
				if !laneFree
					Printdebug("Voice line skipped (her own line still playing after 4 s) : " + debugtext)
				endif
			endif
		endif

		if IsUnconcious()
			AudioUtil.DuckGroup("pc_low")
			AudioUtil.DuckGroup("pc_high")
			AudioUtil.DuckGroup("pc_orgasm")
		endif

		;re-check: the scene may have ended - or a menu frozen it - during the pre-delay wait
		if laneFree && !TrackerRemoved && !SLOVE_Utils.GamePaused()
			String pcGroup = "pc_low"
			if soundPriority >= 3
				pcGroup = "pc_orgasm"     ;climax cries ride their own volume bus (voice.orgasmvolume)
			elseif soundPriority > 1
				pcGroup = "pc_high"
			endif
			;see the Non-PC branch above for why the facts are built here and logged
			String pcFacts = BuildFacts(audioActor, extraFacts, actDir, actPlace, actImp)
			Printdebug("PC voice facts : " + debugtext + " (folder " + soundToPlay + ") [" + pcFacts + "]")
			MasterScript.PlaySound(soundToPlay, audioActor, waitForCompletion, pcGroup, voiceChannel, pcFacts)
		endif

		currentlyPlayingSoundCount = currentlyPlayingSoundCount - 1

		if currentlyPlayingSoundCount ==0
			;TrackerRemoved: don't undo RemoveTracker's end-of-scene silence window
			if !IsUnconcious() && !TrackerRemoved
				AudioUtil.UnduckGroup("pc_low")
				AudioUtil.UnduckGroup("pc_high")
				AudioUtil.UnduckGroup("pc_orgasm")
			endif
		endif
	else
		;line dropped because another line from this speaker is still playing and this
		;one isn't high-priority - logged so the drop isn't silently invisible (this is
		;why printdebug seemed to only explain a fraction of the plays)
		Printdebug("Voice line skipped (busy: another line playing, priority<=1) : " + debugtext)
		Utility.Wait(Utility.RandomFloat(1, 2))
	EndIf

EndFunction


Bool Function IsEarlyToCum()
	Return currentstage <= 2 && partnerOrgasmCount < 2
EndFunction

Bool Function ShouldPlayMaleOrgasmHype()
	;SLO VE: high SLSO enjoyment OR an authored HentaiRim intense tag on the climax (final)
	;stage - the tag fallback covers setups where SLSO never feeds enjoyment. teasedClosetoorgasm
	;is an INTERNAL latch set inside the male hype path; gating entry on it deadlocked the
	;whole branch (same bug as femaleCloseToOrgasm), so it must NOT appear here.
	return mainMaleEnjoyment >= MaleOrgasmHypeEnjoyment || (ASLCurrentlyintense && IsfinalStage())
EndFunction

;make romantic comment
Function MakeRomanticCommentIfRightTime()

	PlaySound("LoveyDovey", mainFemaleActor, debugtext="LoveyDovey")

	timeOfLastRomanticRemark = MasterScript.GetTimeTotal()

EndFunction

Bool Function ShouldMakeRomanticComment()
	if femaleisvictim()
		return false
	elseIf MasterScript.GetTimeTotal() - timeOfLastRomanticRemark < 60 ;Too soon. Romantic comments should be spaced out and rare
		Return False
	ElseIf !IsgettingPenetrated() && Currentstage <= 2
		Return Utility.RandomFloat(0.0, 1.0) < 0.1
	else
		return false
	EndIf
EndFunction


Bool Function FePartnerIsSatisfied()

	Return femaleRecordedOrgasmCount > utility.randomint(2,3)
endfunction


Bool Function PossiblyAskForCumInSpecificLocation()

	if IsGettingDoublePenetrated()
		if Utility.RandomFloat(0.0, 1.0) < 0.3
			PlaySound("AskForAnalCum", mainFemaleActor, debugtext = "AskForAnalCum", extraFacts = "theirs", actDir = "rcv", actPlace = "anal")
		else
			PlaySound("AskForVaginalCum", mainFemaleActor, debugtext = "AskForVaginalCum", extraFacts = "theirs", actDir = "rcv", actPlace = "vaginal")
		endif
	elseif IsGettingVaginallyPenetrated()
		PlaySound("AskForVaginalCum", mainFemaleActor, debugtext = "AskForVaginalCum", extraFacts = "theirs", actDir = "rcv", actPlace = "vaginal")
	elseif IsGettingAnallyPenetrated()
		PlaySound("AskForAnalCum", mainFemaleActor, debugtext = "AskForAnalCum", extraFacts = "theirs", actDir = "rcv", actPlace = "anal")

	elseif IsSuckingoffOther()
		PlaySound("AskForOralCum", mainFemaleActor, debugtext = "AskForOralCum", extraFacts = "theirs", actDir = "giv", actPlace = "oral")
	endif

	return false
EndFunction

Function PossiblyRemarkOnCumLocation()
	;Go ahead with remark
	;the location was snapshotted at his orgasm (CameInHole: her receiving side
	;only, and only for a partner with something to spill); the labels have moved
	;on since, so the direction is stated by the remark itself rather than re-derived
	If locationOfLastPartnerOrgasm == 1
		PlaySound("CameInMouth", mainFemaleActor, debugtext = "CameInMouth", extraFacts = "theirs", actDir = "giv", actPlace = "oral")
		Utility.Wait(Utility.RandomFloat(0.75, 1.75))

	ElseIf locationOfLastPartnerOrgasm == 2
		PlaySound("CameInPussy", mainFemaleActor, debugtext = "CameInPussy", extraFacts = "theirs", actDir = "rcv", actPlace = "vaginal")
		Utility.Wait(Utility.RandomFloat(0.75, 1.75))

	ElseIf locationOfLastPartnerOrgasm == 3
		PlaySound("CameInAss", mainFemaleActor, debugtext = "CameInAss", extraFacts = "theirs", actDir = "rcv", actPlace = "anal")
		Utility.Wait(Utility.RandomFloat(0.75, 1.75))

	EndIf
EndFunction

Function PossiblyRemarkOnCumLocationVarB()
	;Go ahead with remark
	;the location was snapshotted at his orgasm (CameInHole: her receiving side
	;only, and only for a partner with something to spill); the labels have moved
	;on since, so the direction is stated by the remark itself rather than re-derived
	;SkipWait: PlayEndingVarB has just waited and checked that she is free. PlaySound's
	;own 1-2 s pre-delay would reopen that window, and a cry starting inside it ducks
	;pc_low, so the line would play muted with the once-per-scene latch spent
	If locationOfLastPartnerOrgasm == 1
		;Ending Orgasmed Inside Mouth
		PlaySound("CameInMouth", mainFemaleActor, debugtext = "Ending Orgasmed Inside Mouth", SkipWait = true, extraFacts = "theirs", actDir = "giv", actPlace = "oral")
		Utility.Wait(Utility.RandomFloat(0.75, 1.75))

	ElseIf locationOfLastPartnerOrgasm == 2
		;Ending Orgasmed Inside Pussy
		PlaySound("CameInPussy", mainFemaleActor, debugtext = "Ending Orgasmed Inside Pussy", SkipWait = true, extraFacts = "theirs", actDir = "rcv", actPlace = "vaginal")
		Utility.Wait(Utility.RandomFloat(0.75, 1.75))

	ElseIf locationOfLastPartnerOrgasm == 3
		;Ending Orgasmed Inside Ass
		PlaySound("CameInAss", mainFemaleActor, debugtext = "Ending Orgasmed Inside Ass", SkipWait = true, extraFacts = "theirs", actDir = "rcv", actPlace = "anal")
		Utility.Wait(Utility.RandomFloat(0.75, 1.75))

	ElseIf femaleRecordedOrgasmCount > 0 && MasterScript.GetTimeTotal() - timeOfLastAfterOrgasmReaction > 10.0
		;she came, he did not finish in her (outside, a woman partner, no cock): her
		;orgasm comment with the scene's climax fact. Only when SHE came: every B pack
		;that predates the climax facts holds only her afterglow in After Orgasm
		;Comments, untagged, so a scene where only he came stays silent, as before.
		;Not within 10 s of her reaction to her climax, which just said this folder
		PlaySound("AfterOrgasmRemarks", mainFemaleActor, soundPriority = 1, debugtext = "After Orgasm Comments", SkipWait = true, extraFacts = EndingClimaxFacts())

	EndIf
EndFunction

bool ishugepp

Bool function IshugePP()

	if EnableHugePPScenario != 1
		return false
	endif
	return MasterScript.IsHugePP(mainMaleActor) ;SLO VE: SOS/TNG/race-name logic lives in the director now
EndFunction


Bool Function IsLeadIN()
	return Stimulationlabel == "LDI" && PenisActionlabel == "LDI" && Penetrationlabel == "LDI" && OralLabel == "LDI" && EndingLabel == "LDI"
endfunction


Bool Function FemaleIsVictim()
	return MasterScript.IsSubmissive(mainFemaleActor) && !ASLisBroken() && EnableVictimScenario == 1
EndFunction

Bool Function MaleIsVictim()
	return MasterScript.IsSubmissive(mainMaleActor) && EnableVictimScenario == 1
EndFunction

Function SyncStageState()

	bool StageTransitioning = false

	if DirectorLastLabelTime != MasterScript.GetDirectorLastLabelTime()
		CurrentSceneid = MasterScript.GetActiveSceneId()
		currentstage = MasterScript.GetStageNum()
		timeOfLastStageStart = MasterScript.GetTimeTotal()

		ishugepp = ishugePP()
		printdebug("ishugepp Scenario : " + ishugepp)
		UpdateLabels(PCPosition) ;update only for PC
		StageTransitioning = true
		;set intensity
		ASLpreviouslyintense = ASLcurrentlyIntense

		if stringutil.find(Labelsconcat ,"1F") > -1 || IsGettingInsertedBig()
			ASLTagIntense = true
		else
			ASLTagIntense = false
		endif
		;overlay enjoyment onto the label baseline (see PerformInitialization)
		ASLCurrentlyintense = (intenseenjoyment > 0 && mainFemaleEnjoyment >= intenseenjoyment) || (ASLTagIntense && !intenseFromBarOnly)

		if currentstage <= 2
			ReactedtoFemaleOrgasmThisSession = false
			ReactedtoPartnerOrgasmThisSession = false
			teasedClosetoorgasm = false
		endif

		DirectorLastLabelTime = MasterScript.GetDirectorLastLabelTime()
		printdebug("Stage is intense? : " + ASLCurrentlyintense)
	endif

	;Play advance stage words
	if StageTransitioning && actorWithSceneTrackerSpell == mainFemaleActor && !IsfinalStage()

		printdebug("Stage Transitioning")
		ASLPlayStageTransition()
	endif

endfunction

Function PlayLeadIn() ;no relevant tags
	if VoiceVariation == "B"
		PlayLeadInVarB()
		return
	endif
	printdebug("Play Lead In")

	if currentstage < 3 && !femaleisvictim() ;greets only on first 2 stages

		if  ShouldMakeRomanticComment()
			MakeRomanticCommentIfRightTime()
		elseif ishugepp && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonLeadinStage
			PlaySound("GreetLoadedFamiliar", mainFemaleActor, debugtext = "GreetLoadedFamiliar")
			;make greeting at 7% chance at 1st stage
		elseif Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonLeadinStage && Currentstage == 1
			ASLMakeGreetingToMalePartner()
		endif
	endif

	if PrevEndingLabel == "ENO" || PrevEndingLabel == "ENI"; for some reason if the EN stage was extended into LI
		PlaySound("AfterOrgasmExclamations", mainFemaleActor, debugtext = "AfterOrgasmExclamations")
	elseif Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonLeadinStage * 2 && mainFemaleEnjoyment >= 50 && !FemaleIsVictim()
		PlaySound("ReadyToGetGoing", mainFemaleActor, debugtext = "ReadyToGetGoing")
	else

		PlayBreathyorforeplaysound()

	endif

endfunction

Function PlayLeadInVarB() ;no relevant tags
	printdebug("Play Lead In")

	if ASLisBroken()
		;Broken Begging
		PlaySound("GreetLover", mainFemaleActor, debugtext = "Broken Begging")
	else
		PlayMoanonlyVarB()
	endif

endfunction

Function PlayKissing()
	if VoiceVariation == "B"
		PlayKissingVarB()
		return
	endif
	printdebug("Play Kissing")

	if  ShouldMakeRomanticComment()
		MakeRomanticCommentIfRightTime()
	else
		;dont say make any noise while kissing. let Enjoyment make the kissing sound
		if useblowjobsoundforkissing == 1
			PlaySound("BlowjobActionSoft", mainFemaleActor, debugtext = "BlowjobActionSoft")
		else
			Utility.wait(3)
		endif


	endif
endfunction


Function PlayKissingVarB()
	printdebug("Play Kissing")
	;Kissing
	PlaySound("MaleOrgasmReactionLover", mainFemaleActor, debugtext = "Kissing")
endfunction

Function PlayRimjob()
	printdebug("Play Rimjob")

	;Rimjob* pools mirror the Licking ladder one-to-one (forced/comments/intense/soft;
	;comments reuse the blowjob comment chance). Same folder names in the A and B
	;layouts. A pack without them degrades through the config alias/fallback layer to
	;its own Licking*/Blowjob* audio, then stock (see SLOVE_voices.toml).
	if MasterScript.HasSceneTag("Forced") || femaleisvictim()
		PlaySound("RimjobForced", mainFemaleActor, debugtext = "Rimjob Forced", actDir = "giv", actPlace = "oral", actImp = "none")
	elseif Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonBlowjobStage && currentstage > 1 && !ASLIsBroken()
		PlaySound("RimjobComments", mainFemaleActor, debugtext = "Rimjob Comments", actDir = "giv", actPlace = "oral", actImp = "none")
	elseif ASLcurrentlyIntense
		PlaySound("RimjobIntense", mainFemaleActor, debugtext = "Rimjob Intense", actDir = "giv", actPlace = "oral", actImp = "none")
	else
		PlaySound("Rimjob", mainFemaleActor, debugtext = "Rimjob", actDir = "giv", actPlace = "oral", actImp = "none")
	endif

endfunction

Function PlayCunnilingus()
	printdebug("Play Cunnilingus")

	;Licking* pools use the SAME folder names in every pack layout (no legacy A
	;spelling), so one ladder serves A and B packs - mirroring PlayBlowjobVarB's
	;forced/comments/intense/soft split. A pack missing a folder degrades through
	;the config alias/fallback layer to its own Blowjob* audio, then stock (see
	;SLOVE_voices.toml). Comments reuse the blowjob comment chance - same beat.
	if MasterScript.HasSceneTag("Forced") || femaleisvictim()
		PlaySound("LickingForced", mainFemaleActor, debugtext = "Licking Forced", actDir = "giv", actPlace = "oral", actImp = "none")
	elseif Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonBlowjobStage && currentstage > 1 && !ASLIsBroken()
		PlaySound("LickingComments", mainFemaleActor, debugtext = "Licking Comments", actDir = "giv", actPlace = "oral", actImp = "none")
	elseif ASLcurrentlyIntense
		PlaySound("LickingIntense", mainFemaleActor, debugtext = "Licking Intense", actDir = "giv", actPlace = "oral", actImp = "none")
	else
		PlaySound("Licking", mainFemaleActor, debugtext = "Licking", actDir = "giv", actPlace = "oral", actImp = "none")
	endif

endfunction

;Her wordless moan behind one of his lines. With her mouth on him and nothing
;inside her it is the blowjob pool: the penetration grunts are open-mouthed.
;A licking or rimming mouth plays its own pool, and the grunts are kept for when
;she is in fact penetrated.
Function PlayMoanUnderHisLine(Bool a_intense)
	if IsSuckingoffOther() && !IsgettingPenetrated()
		if a_intense
			PlaySound("BlowjobActionIntense", mainFemaleActor, soundPriority = 1 , debugtext = "Blowjob Action Intense")
		else
			PlaySound("BlowjobActionSoft", mainFemaleActor, soundPriority = 1 , debugtext = "Blowjob Action")
		endif
	elseif PlayLickingMoan(a_intense)
		;her mouth is licking or rimming: that pool has played (it keeps its own
		;intense + penetrated fall-through to the grunts below)
	elseif !IsgettingPenetrated() && !IsGivingAnalPenetration() && !IsGivingVaginalPenetration()
		;no penetration either way: just breathe...
		if a_intense
			PlaySound("BreathyIntense", mainFemaleActor, soundPriority = 1 , debugtext = "Breathing Intense")
		else
			PlaySound("BreathySoft", mainFemaleActor, soundPriority = 1 , debugtext = "Breathing")
		endif
	elseif a_intense
		;debugtext carries the on-disk B-folder name so a Variation-B pack voices
		;its own grunt here (PlaySound's per-actor VarB remap); an A / stock slot
		;ignores it and the camelCase category falls back to F0/F0B stock moans.
		;Without it these background moans played STOCK even with a VarB pack.
		PlaySound("NearOrgasmNoises", mainFemaleActor, soundPriority = 1 , debugtext = "Penetrated Grunt Intense")
	else
		PlaySound("PenetrativeGrunts", mainFemaleActor, soundPriority = 1 , debugtext = "Penetrated Grunt")
	endif
EndFunction

Function PlayMaleComments()

	;voice.mouthbusymoanonly: her moan under his line is a grunt or a breath, open-mouthed.
	;With her mouth busy it is skipped; her oral beat follows in the same update
	bool herquiet = MoanOnly != 1 && QuietNow()

	if (Primarystagelabel == "LDI" || IsGettingStimulated()) && !IsgettingPenetrated() && Currentstage < 3

		PlaySound("Aroused", mainFemaleActor, soundPriority = 2  , voiceActor = PickSpeakingMale())

		;B names (see PlayMoanUnderHisLine): same faces as the A names they replace
		if herquiet
			;nothing: her mouth is busy
		elseif	ASLisBroken()
			PlaySound("AfterOrgasmExclamations", mainFemaleActor, soundPriority = 1 , debugtext = "Panting")
		else
			PlaySound("ForeplaySoft", mainFemaleActor, debugtext = "Breathing")
		endif

	elseif ShouldPlayMaleOrgasmHype()


		PlaySound("AboutToCum", mainFemaleActor,  soundPriority = 2 , waitForCompletion = False , debugtext = "AboutToCum" , voiceActor = mainMaleActor)
		;female background moaning

		if IsUnconcious()
			return
		elseif herquiet
			;nothing: her mouth is busy
		elseif ASLisBroken()
			PlaySound("AfterOrgasmExclamations", mainFemaleActor, soundPriority = 1 , debugtext = "Panting")
		else
			PlayMoanUnderHisLine(ASLCurrentlyintense)
		endif

	elseif MaleIsVictim() || IsFemdom()
		;male say something
		PlaySound("TeaseAggressivePartner", mainFemaleActor, soundPriority = 2 , waitForCompletion = False  , voiceActor = PickSpeakingMale())
		;female background moaning
		if IsUnconcious()
			return
		elseif herquiet
			;nothing: her mouth is busy
		elseif ASLisBroken()
			PlaySound("AfterOrgasmExclamations", mainFemaleActor, soundPriority = 1 , debugtext = "Panting")
		else
			PlayMoanUnderHisLine(false)

		endif



	elseif  CurrentPenetrationLvl() >= 2 && ASLCurrentlyintense

		;male say something
		if IsUnconcious()
			return
		elseif femaleisvictim()
			PlaySound("Aggressive", mainFemaleActor, soundPriority = 2 , waitForCompletion = False  , debugtext="Aggressive" , voiceActor = PickSpeakingMale())
		else
			PlaySound("StrugglingSubtle", mainFemaleActor, soundPriority = 2 , waitForCompletion = False  , debugtext="StrugglingSubtle" , voiceActor = PickSpeakingMale())
		endif
		;female background moaning

		if !herquiet
			PlaySound("NearOrgasmNoises", mainFemaleActor, soundPriority = 1 , debugtext = "Penetrated Grunt Intense")
		endif

	elseif	CurrentPenetrationLvl() >= 2 && !ASLCurrentlyintense
		;female background moaning
		PlaySound("StrugglingEarly", mainFemaleActor, soundPriority = 2 , waitForCompletion = False , debugtext = "StrugglingEarly" , voiceActor = PickSpeakingMale())

		if IsUnconcious()
			return
		elseif herquiet
			;nothing: her mouth is busy
		elseif ASLisBroken()
			PlaySound("AfterOrgasmExclamations", mainFemaleActor, soundPriority = 1 , debugtext = "Panting" )
		else
			PlaySound("PenetrativeGrunts", mainFemaleActor,soundPriority = 1 , debugtext = "Penetrated Grunt")

		endif


	endif

endfunction

;Ambient male-partner moaning, the male mirror of PlayCreatureBreathing: each
;non-PC male moans on his own randomized cooldown (halved on intense stages) in
;EVERY scene. Gated by enablemalevoice (the male master switch) AND malemoaning.
;The moan category resolves against his male slot and backfills to the M0-M0D
;stock (SexLab vMaleMoan01-04) via `fallback`, so the spoken-only packs still moan.
;The male PC is excluded (sceneMales holds non-PC males) - he moans via PlayMoanonly.
Function PlayMaleMoaning()
	if enablemalemoaning != 1 || EnableMaleVoice != 1 || sceneMales.length == 0 || TrackerRemoved
		return
	endif
	Float now = MasterScript.GetTimeTotal()
	if now - lastMaleMoanTime < maleMoanCooldown
		return
	endif
	Actor m = sceneMales[Utility.RandomInt(0, sceneMales.length - 1)]
	if m == None
		return
	endif
	lastMaleMoanTime = now
	Float minPause = malemoanmininterval
	Float maxPause = malemoanmaxinterval
	if maxPause < minPause ;two separate settings: a longest below the shortest gives the shortest
		maxPause = minPause
	endif
	if ASLCurrentlyintense
		minPause = minPause / 2.0
		maxPause = maxPause / 2.0
	endif
	maleMoanCooldown = Utility.RandomFloat(minPause, maxPause)
	;played ON the male (actorMakingSound = m) so PlaySound routes him through the
	;partner branch (partner_low group, his own channel), never the PC path
	if ASLCurrentlyintense
		PlaySound("NearOrgasmNoises", m, soundPriority = 1, waitForCompletion = False, debugtext = "NearOrgasmNoises")
	else
		PlaySound("PenetrativeGrunts", m, soundPriority = 1, waitForCompletion = False, debugtext = "PenetrativeGrunts")
	endif
EndFunction

;SLO VE: dropped - LinearScenePlayFemalePreFinalStage/VarB and
;LinearScenePlayFemalePostOrgasm/VarB (only reachable from the commented-out
;linear-scene block in OnUpdate; linear scenes were never ported)

Function PlayBlowjob()
	if VoiceVariation == "B"
		PlayBlowjobVarB()
		return
	endif


	if VoiceVariation == "A"
		if Utility.RandomFloat(0.0, 1.0) <= ChanceToCommentonBlowjobStage && ASLcurrentlyIntense
			PlaySound("AppreciatePartner", mainFemaleActor, debugtext = "AppreciatePartner", actDir = OralDir(), actPlace = "oral")
		elseif Utility.RandomFloat(0.0, 1.0) <= ChanceToCommentonBlowjobStage && !femaleisvictim() && !ASLIsBroken() && !ASLcurrentlyIntense
			PlaySound("BlowjobRemarks", mainFemaleActor, debugtext = "BlowjobRemarks", actDir = OralDir(), actPlace = "oral")
		elseif ASLcurrentlyIntense
			PlaySound("BlowjobActionIntense", mainFemaleActor, debugtext = "BlowjobActionIntense", actDir = OralDir(), actPlace = "oral")
		else
			PlaySound("BlowjobActionSoft", mainFemaleActor, debugtext = "BlowjobActionSoft", actDir = OralDir(), actPlace = "oral")
		endif
	else
		if Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonBlowjobStage && currentstage > 1 && !femaleisvictim() && !ASLIsBroken()
			PlaySound("BlowjobRemarks", mainFemaleActor, debugtext = "BlowjobRemarks", actDir = OralDir(), actPlace = "oral")
		elseif ASLcurrentlyIntense
			PlaySound("BlowjobActionIntense", mainFemaleActor, debugtext = "BlowjobActionIntense", actDir = OralDir(), actPlace = "oral")
		else
			PlaySound("BlowjobActionSoft", mainFemaleActor, debugtext = "BlowjobActionSoft", actDir = OralDir(), actPlace = "oral")
		endif
	endif



endfunction


Function PlayBlowjobVarB()

	if Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonBlowjobStage && currentstage > 1 && !femaleisvictim() && !ASLIsBroken()
		if MasterScript.HasSceneTag("Forced") || IsgettingPenetrated()
			;Blowjob Forced Comments
			PlaySound("NoticeMaleWantsMore", mainFemaleActor, debugtext = "Blowjob Forced Comments", actDir = OralDir(), actPlace = "oral")
		elseif ASLcurrentlyIntense
			;Blowjob Comments Intense
			PlaySound("AppreciatePartner", mainFemaleActor, debugtext = "Blowjob Comments Intense", actDir = OralDir(), actPlace = "oral")
		else
			;Blowjob Comments
			PlaySound("BlowjobRemarks", mainFemaleActor, debugtext = "Blowjob Comments", actDir = OralDir(), actPlace = "oral")
		endif
	elseif MasterScript.HasSceneTag("Forced") || IsgettingPenetrated()
		;Blowjob Forced
		PlaySound("AskForAnal", mainFemaleActor, debugtext = "Blowjob Forced", actDir = OralDir(), actPlace = "oral")
	elseif ASLcurrentlyIntense
		;Blowjob Action Intense
		PlaySound("BlowjobActionIntense", mainFemaleActor, debugtext = "Blowjob Action Intense", actDir = OralDir(), actPlace = "oral")
	else
		;Blowjob Action
		PlaySound("BlowjobActionSoft", mainFemaleActor, debugtext = "Blowjob Action", actDir = OralDir(), actPlace = "oral")
	endif

	If femaleCloseToOrgasm() && IsgettingPenetrated() ;When female close to orgasm
		CommentedClosetoOrgasm = true
	endif
endfunction

Function PlayStimulatingOthers()
	if VoiceVariation == "B"
		PlayStimulatingOthersVarB()
		return
	endif
	printdebug("Play Stimulating Others")

	;after close to orgasm handling
	if	Utility.RandomFloat(0.0, 1.0) < ChanceToCommentononAttackingStage/3 && !FemaleIsVictim()
		PlaySound("Amused", mainFemaleActor, debugtext = "Amused")
	else
		PlayBreathyorforeplaysound()
	EndIf

EndFunction

Function PlayStimulatingOthersVarB()
	printdebug("Play Stimulating Others")

	if !femaleisvictim() && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentononAttackingStage
		if ASLisBroken()
			;Broken Begging
			PlaySound("GreetLover", mainFemaleActor, debugtext = "Broken Begging")
		elseif IsFemdom()
			if Utility.RandomInt(1,2) == 1
				;Foreplay Femdom Comments
				PlaySound("Satisfied", mainFemaleActor, debugtext = "Foreplay Femdom Comments")
			else
				;Amused
				PlaySound("Amused", mainFemaleActor, debugtext = "Amused")
			endif
		elseif isTitfuckOthers
			;Foreplay BoobJob Comments
			PlaySound("ForeplayIntense", mainFemaleActor, debugtext = "Foreplay BoobJob Comments")
		elseif isHandjobOthers
			;Foreplay Handjob Comments
			PlaySound("ForeplaySoft", mainFemaleActor, debugtext = "Foreplay Handjob Comments")
		elseif IsFootjobOthers
			;Foreplay FootJob Comments
			PlaySound("MadeMeCumSoMuch", mainFemaleActor, debugtext = "Foreplay FootJob Comments")
		endif
	else
		PlayMoanonlyVarB()
	EndIf

EndFunction


Function PlayStimulatedHard()
	if VoiceVariation == "B"
		PlayStimulatedHardVarB()
		return
	endif
	printdebug("Play Stimulated Hard (Huge non Penile insertion)")


	if CommentedClosetoOrgasm
		PlaySound("SensitivePleasure", mainFemaleActor, debugtext = "SensitivePleasure")
	else
		if Utility.RandomFloat(0.0, 1.0) < 0.8
			PlaySound("SensitivePleasure", mainFemaleActor, debugtext = "SensitivePleasure")
		else
			PlaySound("Oh", mainFemaleActor,soundPriority = 2 , debugtext = "Oh")
			Utility.Wait(Utility.RandomFloat(1.0, 2.0))
			PlaySound("AfterGape", mainFemaleActor, soundPriority = 2 , debugtext = "AfterGape")
		endif
	endif

EndFunction

Function PlayStimulatedHardVarB()
	printdebug("Play Stimulated Hard (Huge non Penile insertion) Var B")


	if CommentedClosetoOrgasm
		PlayMoanonly()

	else
		;Penetrated Grunt Victim Intense
		PlaySound("CumTogetherTease", mainFemaleActor, debugtext = "Penetrated Grunt Victim Intense")

	endif

EndFunction

Function PlayGettingStimulated()
	if VoiceVariation == "B"
		PlayGettingStimulatedVarB()
		return
	endif

	printdebug("Play Getting Stimulated")
	;------------------INTENSE-------------------
	if ASLCurrentlyintense

		if CommentedClosetoOrgasm
			PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "NearOrgasmNoises")

		else ;After Handling close to Orgasm
			PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
		EndIf

		;------------------ NOt INTENSE-------------------
	else
		if CommentedClosetoOrgasm
			PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
		else
			;after handling close to orgasm
			If femaleisvictim() && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentUnamused
				PlaySound("Unamused", mainFemaleActor, debugtext = "Unamused")
			else
				PlayBreathyorforeplaysound()
			EndIf
		endif
	endif

EndFunction

Function PlayGettingStimulatedVarB()

	printdebug("Play Getting Stimulated Var B")
	;------------------INTENSE-------------------

	if CommentedClosetoOrgasm
		PlayMoanonlyVarB()
	elseif Utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage
		if femaleisvictim()
			;Stimulated Victim Comments
			PlaySound("GreetLoadedFamiliar", mainFemaleActor, debugtext = "Stimulated Victim Comments")
		else
			;Stimulated Comments
			PlaySound("MaleOrgasmNonOral", mainFemaleActor, debugtext = "Stimulated Comments")
		endif
	else
		PlayMoanonlyVarB()
	EndIf


EndFunction



Function PlayFuckingOthers()
	if VoiceVariation == "B"
		PlayFuckingOthersVarB()
		return
	endif
	printdebug("Play Fucking Others")

	if CommentedClosetoOrgasm
		if ASLcurrentlyintense
			PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
		else
			PlayBreathyorforeplaysound()
		endif
	else
		;after close to orgasm handling
		if	Utility.RandomFloat(0.0, 1.0) < ChanceToCommentononAttackingStage/3
			PlaySound("Amused", mainFemaleActor, debugtext = "Amused")
		else
			if ASLcurrentlyintense
				PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
			else
				PlayBreathyorforeplaysound()
			endif
		EndIf

	endif

EndFunction


Function PlayFuckingOthersVarB()
	printdebug("Play Fucking Others Var B")

	if CommentedClosetoOrgasm
		PlayMoanonlyVarB()
	elseif Utility.RandomFloat(0.0, 1.0) < ChanceToCommentononAttackingStage
		;dedicated giving-penetration comment beat: packs that voice it ship the
		;folder (tags refine inside - the facts already carry giv/place/implement);
		;packs that don't fall to Amused via [category_fallbacks.female], the
		;category this beat requested before. No variation gate - coverage is the
		;pack's own folder, exactly like Licking/Rimjob.
		PlaySound("Penetrating Comments", mainFemaleActor, debugtext = "Penetrating Comments")

	else
		PlayMoanonlyVarB()
	endif

EndFunction



Function PlayBrokenVarB()
	printdebug("Play Broken Var B")
	if CommentedClosetoOrgasm
		PlayMoanonlyVarB()
	elseif (IsGettingAnallyPenetrated() || IsGettingVaginallyPenetrated()) && (Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonIntenseStage)
		if ASLCurrentlyintense
			;Penetrated Broken Comments Intense
			PlaySound("BeforeGape", mainFemaleActor, soundPriority = 1 , debugtext = "Penetrated Broken Comments Intense")
		else
			;Penetrated Broken Comments
			PlaySound("AfterOrgasmArouse", mainFemaleActor, soundPriority = 1 , debugtext = "Penetrated Broken Comments")
		endif
	else
		PlayMoanonlyVarB()
	endif
endfunction

Function PlayCowgirl()
	if VoiceVariation == "B"
		PlayCowgirlVarB()
		return
	endif

	printdebug("Play Cowgirl")

	if CommentedClosetoOrgasm
		if ASLcurrentlyintense
			PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "NearOrgasmNoises")
		else
			PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
		endif
	else
		;make greeting
		if Utility.RandomFloat(0.0, 1.0)  < ChanceToCommentonNonIntenseStage && currentstage == 1 && GreetedMalePartner == false && !ASLCurrentlyintense
			ASLMakeGreetingToMalePartner()
			GreetedMalePartner = true
		endif

		If Utility.RandomFloat(0.0, 1.0) < ChanceToCommentononAttackingStage ; femdom comments
			if Utility.RandomInt(1,2) == 1
				PlaySound("OnTheAttack", mainFemaleActor, debugtext = "OnTheAttack")
			else
				PlaySound("Amused", mainFemaleActor, debugtext = "Amused")
			endif
		elseif ishugepp && Utility.RandomFloat(0.0, 1.0)  < ChanceToCommentonNonIntenseStage && !ASLcurrentlyIntense
			PlaySound("InAwe", mainFemaleActor, debugtext = "InAwe")
		elseif Utility.RandomFloat(0.0, 1.0)  < ChanceToCommentonNonIntenseStage && !ASLcurrentlyIntense
			if Utility.randomint(1,2) == 1
				PossiblyAskForCumInSpecificLocation()
			else
				PlaySound("PenetrativeCommentsSoft", mainFemaleActor, debugtext = "PenetrativeCommentssoft")
			endif
		elseif Utility.RandomFloat(0.0, 1.0)  < ChanceToCommentonIntenseStage && ASLcurrentlyIntense
			PlaySound("PenetrativeCommentsIntense", mainFemaleActor, debugtext = "PenetrativeCommentsIntense")
		else
			if ASLcurrentlyintense
				PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "NearOrgasmNoises")
			else
				PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
			endif
		EndIf

	endif

EndFunction


Function PlayCowgirlVarB()

	printdebug("Play Cowgirl VarB")

	if CommentedClosetoOrgasm
		PlayMoanonlyVarB()
	else

		If !ASLCurrentlyintense && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentononAttackingStage ; femdom comments
			;amused
			PlaySound("Amused", mainFemaleActor, debugtext = "Amused")
		endif

		If Utility.RandomFloat(0.0, 1.0) < ChanceToCommentononAttackingStage ; femdom comments
			if ASLCurrentlyintense
				;Penetrated Comments Femdom Intense
				PlaySound("SensitivePleasure", mainFemaleActor, debugtext = "Penetrated Comments Femdom Intense")
			else
				;Penetrated Comments Femdom
				PlaySound("PenetrativeCommentsIntense", mainFemaleActor, debugtext = "Penetrated Comments Femdom")
			endif
		else
			PlayMoanonlyVarB()
		EndIf

	endif

EndFunction


Function PlayGettingFuckedbyHugePP() ; when on huge pp scenario
	if VoiceVariation == "B"
		PlayGettingFuckedbyHugePPVarB()
		return
	endif
	printdebug("Play Getting Fucked by Huge PP")

	if CommentedClosetoOrgasm || IsGettingDoublePenetrated()
		PlaySound("SensitivePleasure", mainFemaleActor, debugtext = "SensitivePleasure")
	elseif ASLCurrentlyintense
		if IsGettingAnallyPenetrated() && utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
			PlaySound("IntenseAnal", mainFemaleActor, debugtext = "IntenseAnal")
		elseif Utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
			PlaySound("TeaseAggressivePartner", mainFemaleActor)
		else
			PlaySound("SensitivePleasure", mainFemaleActor, debugtext = "SensitivePleasure")
		endif
	else
		; breath and gape breath and gape. ASL SA FA reserved for large pp creature piston cycle time > 2 seconds
		if Utility.RandomFloat(0.0, 1.0) < 0.5
			PlayBreathyorforeplaysound()
		else
			PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
		endif

		if Utility.RandomFloat(0.0, 1.0) < 0.2
			Utility.Wait(Utility.RandomFloat(1.0, 2.0))
			PlaySound("Oh", mainFemaleActor, soundPriority = 2 , debugtext = "Oh")
			Utility.Wait(1.0)
			PlaySound("AfterGape", mainFemaleActor, soundPriority = 2 , debugtext = "AfterGape")
		endif
	endif

EndFunction

Function PlayGettingFuckedbyHugePPVarB() ; when on huge pp scenario
	printdebug("Play Getting Fucked by Huge PP Var B")

	if CommentedClosetoOrgasm
		PlayMoanonlyVarB()
	elseif IsGettingDoublePenetrated()
		;Penetrated Comments Over The Top
		PlaySound("TeaseAggressivePartner", mainFemaleActor, debugtext = "Penetrated Comments Over The Top")
	elseif ASLCurrentlyintense && utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
		if IsGettingAnallyPenetrated() && utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
			;Penetrated Anal Comments Intense
			PlaySound("IntenseAnal", mainFemaleActor, debugtext = "Penetrated Anal Comments Intense")
		else
			;Penetrated Comments Over The Top
			PlaySound("TeaseAggressivePartner", mainFemaleActor, debugtext = "Penetrated Comments Over The Top")
		endif
	elseif !ASLCurrentlyintense && utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage
		;Penetrated Comments Victim
		PlaySound("RefractoryPeriod", mainFemaleActor, soundPriority = 2 , debugtext = "Penetrated Comments Victim")
	else
		PlayMoanonlyVarB()
	endif

EndFunction


Function PlayMoanonly()
	if VoiceVariation == "B"
		PlayMoanonlyVarB()
		return
	endif
	printdebug("Play Moan only")

	if PlayLickingMoan(ASLcurrentlyIntense)
		return
	endif

	if ASLCurrentlyintense
		if IsSuckingoffOther()
			PlaySound("BlowjobActionIntense", mainFemaleActor, debugtext = "BlowjobActionIntense")
		elseif IsgettingPenetrated()
			PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "NearOrgasmNoises")
		elseif IsGettingStimulated()
			PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
		else
			PlayBreathyorforeplaysound()
		endif

	else
		if IsSuckingoffOther()
			PlaySound("BlowjobActionSoft", mainFemaleActor, debugtext = "BlowjobActionSoft")
		elseif IsgettingPenetrated()
			PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
		elseif isending()
			PlaySound("AfterOrgasmExclamations", mainFemaleActor, debugtext = "AfterOrgasmExclamations")
		else
			PlayBreathyorforeplaysound()
		endif

	endif
endfunction

Function PlayMoanonlyVarB()
	printdebug("Play Moan only")

	if PlayLickingMoan(ASLcurrentlyIntense)
		return
	endif

	if ASLCurrentlyintense
		if IsSuckingoffOther()
			;Blowjob Action Intense
			PlaySound("BlowjobActionIntense", mainFemaleActor, debugtext = "Blowjob Action Intense")
		elseif IsgettingPenetrated()
			if IsGettingDoublePenetrated() || ishugepp()
				;Penetrated Grunt Over The Top
				PlaySound("RomanceMaleThane", mainFemaleActor, debugtext = "Penetrated Grunt Over The Top")
			elseif ASLIsBroken()
				;Penetrated Grunt Intense
				PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "Penetrated Grunt Intense")
			elseif femaleisvictim()
				;Penetrated Grunt Victim Intense
				PlaySound("CumTogetherTease", mainFemaleActor, debugtext = "Penetrated Grunt Victim Intense")
			else
				;Penetrated Grunt Intense
				PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "Penetrated Grunt Intense")
			endif
		elseif IsStimulatingOthers()
			;Breathing
			PlaySound("BreathySoft", mainFemaleActor, soundPriority = 2 , debugtext = "Breathing")
		else
			;Breathing Intense
			PlaySound("BreathyIntense", mainFemaleActor, debugtext = "Breathing Intense")
		endif

	else
		if IsSuckingoffOther()
			;Blowjob Action
			PlaySound("BlowjobActionSoft", mainFemaleActor, debugtext = "Blowjob Action")
		elseif IsgettingPenetrated()
			if ishugepp()
				;Penetrated Grunt Victim
				PlaySound("Unamused", mainFemaleActor, debugtext = "Penetrated Grunt Victim")
			elseif ASLIsBroken()
				;Panting
				PlaySound("AfterOrgasmExclamations", mainFemaleActor, debugtext = "Panting")
			elseif femaleisvictim()
				;Penetrated Grunt Victim
				PlaySound("Unamused", mainFemaleActor, debugtext = "Penetrated Grunt Victim")
			else
				;Penetrated Grunt
				PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "Penetrated Grunt")
			endif
		elseif isending()
			if CurrentPenetrationLvl() == 1 ;oral
				;Blowjob Action
				PlaySound("BlowjobActionSoft", mainFemaleActor, soundPriority = 1 , debugtext = "Blowjob Action")
			elseif CurrentPenetrationLvl() >= 2 ;vaginal anal
				if ishugepp()
					;Panting Heavy
					PlaySound("MyTurnToCum", mainFemaleActor, soundPriority = 2 , debugtext = "Panting Heavy")
				else
					;Panting
					PlaySound("AfterOrgasmExclamations", mainFemaleActor, soundPriority = 2 , debugtext = "Panting")
				endif
			elseif femaleRecordedOrgasmCount > 0 ;orgasm due to stimulation before
				;Panting
				PlaySound("AfterOrgasmExclamations", mainFemaleActor, soundPriority = 2 , debugtext = "Panting")
			else ;no penetration no orgasm no stimulation
				;Breathing
				PlaySound("BreathySoft", mainFemaleActor, soundPriority = 2 , debugtext = "Breathing")
			EndIf
		elseif IsGettingStimulated()
			;Breathing Intense
			PlaySound("BreathyIntense", mainFemaleActor, debugtext = "Breathing Intense")
		else
			;Breathing
			PlaySound("BreathySoft", mainFemaleActor, soundPriority = 2 , debugtext = "Breathing")
		endif

	endif
endfunction

;The wordless beat for a mouth that is licking or rimming, for both moan-only
;functions: without it they answered a licking mouth with open-mouthed breathing
;(they knew the blowjob pools only). True when it played. Same act facts and the
;same intense + penetrated fall-through as PlayCunnilingus / PlayRimjob in the
;dispatch chain, so that stage keeps its penetration grunt - but only where she
;may speak: under QuietNow() the licking pool wins over the penetration, as the
;blowjob pool always has (an open-mouthed grunt from a mouth that is on someone).
;Rim first, as in the chain.

; Climax with her mouth busy: priority 3, so it isn't dropped behind her current line.
; "mine" picks a pack's climax-only oral files when it has them.
Function PlayMouthBusyClimax()
	if IsRimming()
		PlaySound("RimjobIntense", mainFemaleActor, soundPriority = 3, debugtext = "Rimjob Intense", extraFacts = "mine", actDir = "giv", actPlace = "oral", actImp = "none")
	elseif IsCunnilingus()
		PlaySound("LickingIntense", mainFemaleActor, soundPriority = 3, debugtext = "Licking Intense", extraFacts = "mine", actDir = "giv", actPlace = "oral", actImp = "none")
	else
		PlaySound("BlowjobActionIntense", mainFemaleActor, soundPriority = 3, debugtext = "Blowjob Action Intense", extraFacts = "mine", actDir = "giv", actPlace = "oral")
	endif
EndFunction

Bool Function PlayLickingMoan(Bool a_intense)
	if a_intense && IsgettingPenetrated() && !QuietNow()
		return false
	endif
	if IsRimming()
		if a_intense
			PlaySound("RimjobIntense", mainFemaleActor, debugtext = "Rimjob Intense", actDir = "giv", actPlace = "oral", actImp = "none")
		else
			PlaySound("Rimjob", mainFemaleActor, debugtext = "Rimjob", actDir = "giv", actPlace = "oral", actImp = "none")
		endif
		return true
	elseif IsCunnilingus()
		if a_intense
			PlaySound("LickingIntense", mainFemaleActor, debugtext = "Licking Intense", actDir = "giv", actPlace = "oral", actImp = "none")
		else
			PlaySound("Licking", mainFemaleActor, debugtext = "Licking", actDir = "giv", actPlace = "oral", actImp = "none")
		endif
		return true
	endif
	return false
EndFunction

Function PlayGettingFucked()
	if VoiceVariation == "B"
		PlayGettingFuckedVarB()
		return
	endif
	printdebug("Play Getting Fucked")

	;------------------ INTENSE-------------------
	if ASLCurrentlyintense

		if CommentedClosetoOrgasm
			PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "NearOrgasmNoises")
		else ;After Handling close to Orgasm
			if FemaleIsVictim() && Utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
				PlaySound("TeaseAggressivePartner", mainFemaleActor)
			elseIf IsGettingAnallyPenetrated() && Utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
				PlaySound("IntenseAnal", mainFemaleActor, debugtext = "IntenseAnal")
			elseIf IsGettingVaginallyPenetrated() && Utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
				PlaySound("PenetrativeCommentsIntense", mainFemaleActor, debugtext = "PenetrativeCommentsIntense")
			else
				PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "NearOrgasmNoises")
			endif
		EndIf

		;------------------ NOT INTENSE-------------------
	else
		if CommentedClosetoOrgasm
			PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
		else
			;after handling close to orgasm
			If femaleisvictim() && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentUnamused
				PlaySound("Unamused", mainFemaleActor, debugtext = "Unamused")
			elseIf  Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonNonIntenseStage
				PlaySound("PenetrativeCommentsSoft", mainFemaleActor, debugtext = "PenetrativeCommentssoft")
			else
				PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
			EndIf

		endif
	endif
endfunction


Function PlayGettingFuckedVarB()
	printdebug("Play Getting Fucked Var B")

	;------------------ INTENSE-------------------
	if ASLCurrentlyintense

		if CommentedClosetoOrgasm
			PlayMoanonlyVarB()
		elseif Utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
			if FemaleIsVictim()
				;Penetrated Comments Victim Intense
				PlaySound("MissMaleLover", mainFemaleActor, Debugtext = "Penetrated Comments Victim Intense")
			elseIf IsGettingAnallyPenetrated()
				;Penetrated Anal Comments Intense
				PlaySound("IntenseAnal", mainFemaleActor, debugtext = "Penetrated Anal Comments Intense")
			else
				;Penetrated Comments Intense
				PlaySound("LoveyDovey", mainFemaleActor, debugtext = "Penetrated Comments Intense")
			endif
		else
			PlayMoanonlyVarB()
		EndIf

		;------------------ NOT INTENSE-------------------
	else
		if CommentedClosetoOrgasm
			PlayMoanonlyVarB()
		elseif Utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage
			If femaleisvictim()
				;Penetrated Comments VIctim
				PlaySound("RefractoryPeriod", mainFemaleActor, debugtext = "Penetrated Comments VIctim")
			else
				;Penetrated Comments
				PlaySound("PenetrativeCommentsSoft", mainFemaleActor, debugtext = "Penetrated Comments")
			EndIf
		else
			PlayMoanonlyVarB()
		endif
	endif
endfunction

Function PlayGettingFuckedDouble()
	if VoiceVariation == "B"
		PlayGettingFuckedDoubleVarB()
		return
	endif
	printdebug("Play Getting Double Fucked")

	if ASLCurrentlyintense


		if CommentedClosetoOrgasm
			PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "NearOrgasmNoises")
		else ;After Handling close to Orgasm
			If IsGettingAnallyPenetrated() && Utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
				if Utility.Randomint(1,2) == 1
					PlaySound("IntenseAnal", mainFemaleActor, debugtext = "IntenseAnal")
				else
					PlaySound("PenetrativeCommentsIntense", mainFemaleActor, debugtext = "PenetrativeCommentsIntense")
				endif
			else
				if MasterScript.HasSceneTag("Tentacles")
					PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "NearOrgasmNoises")
				else
					PlaySound("SensitivePleasure", mainFemaleActor, debugtext = "SensitivePleasure")
				endif
			endif
		EndIf

		;Not Intense
	else
		if CommentedClosetoOrgasm
			PlaySound("PenetrativeGrunts", mainFemaleActor, debugtext = "PenetrativeGrunts")
		else
			;after handling close to orgasm
			If femaleisvictim() && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentUnamused
				PlaySound("Unamused", mainFemaleActor, debugtext = "Unamused")
			elseIf  Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonNonIntenseStage
				PlaySound("TeaseAggressivePartner", mainFemaleActor, debugtext = "TeaseAggressivePartner")
			else
				if MasterScript.HasSceneTag("Tentacles")
					PlaySound("PenetrativeGrunts", mainFemaleActor, soundPriority = 1 , debugtext = "PenetrativeGrunts")
				else
					PlaySound("NearOrgasmNoises", mainFemaleActor, debugtext = "NearOrgasmNoises")
				endif
			EndIf
		endif
	endif

endfunction


Function PlayGettingFuckedDoubleVarB()
	printdebug("Play Getting Double Fucked Var B")

	if CommentedClosetoOrgasm
		PlayMoanonlyVarB()
	elseif ASLCurrentlyintense && Utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
		PlaySound("TeaseAnal", mainFemaleActor, debugtext = "Penetrated Double Comments")
	elseif !ASLCurrentlyintense && Utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage
		PlaySound("TeaseAnal", mainFemaleActor, debugtext = "Penetrated Double Comments")
	else
		PlayMoanonlyVarB()
	EndIf

endfunction


Function PlayEnding()
	if VoiceVariation == "B"
		PlayEndingVarB()
		return
	endif
	printdebug("PLay Ending")
	;SLO VE: dropped - sr_fillherup thick cum leak chance (cum shaders are not part of SLO VE)

	if AllowMaleVoice()
		if MaleIsVictim()
			PlaySound("TeaseAggressivePartner", mainFemaleActor, soundPriority = 2 , waitForCompletion = False ,debugtext = "TeaseAggressivePartner" , voiceActor = LastOrgasmedPartner(), extraFacts = HisEndingClimaxFacts())
		else
			PlaySound("PostNutRemark", mainFemaleActor, soundPriority = 2 , waitForCompletion = false ,debugtext = "PostNutRemark" , voiceActor = LastOrgasmedPartner(), extraFacts = HisEndingClimaxFacts())
			if	CurrentPenetrationLvl() == 1
				PlaySound("BlowjobActionSoft", mainFemaleActor, debugtext = "BlowjobActionSoft")
			else
				PlaySound("AfterOrgasmExclamations", mainFemaleActor,debugtext = "AfterOrgasmExclamations", extraFacts = EndingClimaxFacts())
			endif
		endif
	endif

	Utility.Wait(Utility.RandomFloat(1.0, 2.0))
	;she is climaxing, or another line of hers is playing: this thread's own
	;PlaySound calls above have returned (PlaySound decrements the counter before it
	;returns), so a non-zero counter is another thread - her climax cry, or her
	;reaction to his climax, which usually lands right as the scene ends. PlaySound
	;would drop the orgasm comment behind it (her low-priority lines are skipped while one
	;plays) with the once-per-scene latch spent. Return; the next update of this
	;ending stage tries again (a scene that ends first loses the line, as on main)
	if SLOVE_Utils.IsOrgasming(mainFemaleActor) || currentlyPlayingSoundCount > 0
		printdebug("Orgasm comment waits: she is climaxing or another line of hers is playing")
		return
	endif
	PlaySound("AfterOrgasmExclamations", mainFemaleActor,debugtext = "AfterOrgasmExclamations", extraFacts = EndingClimaxFacts())

	if commentedcumlocation == false && !femaleisvictim()
		commentedcumlocation = true
		PossiblyRemarkOnCumLocation()
	elseif commentedorgasmremark == false  && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonNonIntenseStage
		If	femaleisvictim() && Utility.RandomFloat(0, 1.0) < ChanceToCommentUnamused * 3
			PlaySound("UnamusedEnd", mainFemaleActor, soundPriority = 1 ,debugtext = "UnamusedEnd", extraFacts = EndingClimaxFacts())
		elseif	femaleRecordedOrgasmCount > Utility.RandomInt(2, 3) && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonNonIntenseStage
			PlaySound("MadeMeCumSoMuch", mainFemaleActor, soundPriority = 1 , debugtext = "MadeMeCumSoMuch", extraFacts = EndingClimaxFacts())
		else
			PlaySound("AfterOrgasmExclamations", mainFemaleActor,debugtext = "AfterOrgasmExclamations", extraFacts = EndingClimaxFacts())
		EndIf
	elseif MasterScript.HasSceneTag("femdom") && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentononAttackingStage
		PlaySound("Amused", mainFemaleActor,debugtext = "Amused", extraFacts = EndingClimaxFacts())
	else
		PlaySound("AfterOrgasmExclamations", mainFemaleActor,debugtext = "AfterOrgasmExclamations", extraFacts = EndingClimaxFacts())
	endif

endfunction


Function PlayEndingVarB()
	printdebug("PLay Ending Var B")
	;SLO VE: dropped - sr_fillherup thick cum leak chance (cum shaders are not part of SLO VE)

	if AllowMaleVoice()
		if MaleIsVictim()
			PlaySound("TeaseAggressivePartner", mainFemaleActor, soundPriority = 2 , waitForCompletion = False ,debugtext = "TeaseAggressivePartner" , voiceActor = LastOrgasmedPartner(), extraFacts = HisEndingClimaxFacts())
		else
			PlaySound("PostNutRemark", mainFemaleActor, soundPriority = 2 , waitForCompletion = false ,debugtext = "PostNutRemark" , voiceActor = LastOrgasmedPartner(), extraFacts = HisEndingClimaxFacts())
		endif
		PlayMoanonlyVarB()
	endif

	Utility.Wait(Utility.RandomFloat(1.0, 2.0))
	;she is climaxing, or another line of hers is playing: this thread's own
	;PlaySound calls above have returned (PlaySound decrements the counter before it
	;returns), so a non-zero counter is another thread - her climax cry, or her
	;reaction to his climax, which usually lands right as the scene ends. PlaySound
	;would drop the orgasm comment behind it (her low-priority lines are skipped while one
	;plays) with the once-per-scene latch spent. Return; the next update of this
	;ending stage tries again (a scene that ends first loses the line, as on main)
	if SLOVE_Utils.IsOrgasming(mainFemaleActor) || currentlyPlayingSoundCount > 0
		printdebug("Orgasm comment waits: she is climaxing or another line of hers is playing")
		return
	endif

	if Utility.RandomFloat(0.0, 1.0) < ChanceToCommentonNonIntenseStage	&& commentedcumlocation == false
		if ASLisBroken()
			;Ending Broken
			PlaySound("GreetFamiliar", mainFemaleActor, debugtext = "Ending Broken", SkipWait = true, extraFacts = EndingClimaxFacts())

		elseif !femaleisvictim()
			PossiblyRemarkOnCumLocationVarB()
		elseif femaleisvictim()
			;Ending Victim Comments
			PlaySound("UnamusedEnd", mainFemaleActor, soundPriority = 1 ,debugtext = "Ending Victim Comments", SkipWait = true, extraFacts = EndingClimaxFacts())
		endif
	else
		PlayMoanonlyVarB()
	endif
	commentedcumlocation = true
endfunction

function PlayBreathyorforeplaysound()

	if ASLCurrentlyintense
		if Utility.RandomFloat(0.0, 1.0) <= 0.5
			PlaySound("ForeplayIntense", mainFemaleActor, debugtext ="Foreplayintense")
		else
			PlaySound("BreathyIntense", mainFemaleActor, debugtext ="BreathyIntense")
		endif
	else
		if Utility.RandomFloat(0.0, 1.0) <= 0.5
			PlaySound("ForeplaySoft", mainFemaleActor, debugtext ="Foreplaysoft")
		else
			PlaySound("BreathySoft", mainFemaleActor, debugtext ="BreathySoft")
		endif
	endif

endfunction

function ASLPlayMaleClosetoOrgasmComments()
	if VoiceVariation == "B"
		ASLPlayMaleClosetoOrgasmCommentsVarB()
		return
	endif
	;Teasing Male Close to Orgasm
	if IsStimulatingOthers() && !IsgettingPenetrated() && !IsGettingStimulated() && HasCock(mainMaleActor) ;a partner who can FINISH: male, MALE CREATURE or schlonged futa. IsVoicedMale answers "can speak", and HasSchlong rejects gender>1, so unifying on it dropped the old getsex==2 arm and every beast partner silently lost this beat

		PlaySound("ReadyToGetGoing", mainFemaleActor, debugtext = "ReadyToGetGoing", extraFacts = "theirs")

	elseif	mainFemaleEnjoyment > femaleorgasmhypeenjoyment && !femaleisvictim() && IsgettingPenetrated()

		PlaySound("CumTogetherTease", mainFemaleActor, soundPriority = 1 , debugtext = "CumTogetherTease", extraFacts = "theirs")

	elseif  FemaleIsVictim() && IsgettingPenetrated()

		PlaySound("PullOut", mainFemaleActor, soundPriority = 2 , debugtext = "PullOut", extraFacts = "theirs")
	elseif IsEarlyToCum()	&& !ASLCurrentlyintense && !femaleisvictim() && IsgettingPenetrated()

		PlaySound("MaleCloseAlready", mainFemaleActor, soundPriority = 1 , debugtext = "MaleCloseAlready" , extraFacts = "theirs")
	elseif IsFemdom() && !ASLCurrentlyintense

		PlaySound("MaleCloseNotice", mainFemaleActor, soundPriority = 1 , debugtext = "MaleCloseNotice", extraFacts = "theirs")

	elseif ASLCurrentlyintense  && IsgettingPenetrated()

		PlaySound("TeaseMaleCloseToOrgasmIntense", mainFemaleActor, soundPriority = 1 , debugtext = "TeaseMaleCloseToOrgasmIntense", extraFacts = "theirs")
	elseif  IsgettingPenetrated()

		PlaySound("TeaseMaleCloseToOrgasmSoft", mainFemaleActor, soundPriority = 1 , debugtext = "TeaseMaleCloseToOrgasmSoft", extraFacts = "theirs")

	endif

	if Utility.RandomFloat(0.0, 1.0) < chancetocommentwhenmaleclosetoorgasm && !femaleisvictim()
		Utility.Wait(Utility.RandomFloat(1.0, 3.0))
		PossiblyAskForCumInSpecificLocation()
	endif

	teasedClosetoorgasm = true

endfunction

function ASLPlayMaleClosetoOrgasmCommentsVarB()

	;every beat below is about his load (pull out, where to finish): a partner with
	;nothing to spill - a woman without a schlong, strap-on or not - gets her moan
	if !HasCock(mainMaleActor)
		PlayMoanonlyVarB()
		teasedClosetoorgasm = true
		return
	endif

	if !FemaleIsVictim() && IsStimulatingOthers() && !IsgettingPenetrated() && HasCock(mainMaleActor) ;a partner who can FINISH - see the twin gate above
		if IsGettingStimulated()
			PlaySound("ReadyToGetGoing", mainFemaleActor, debugtext = "Ready To Get Going", extraFacts = "theirs")
		else
			;Foreplay Tease Orgasm
			PlaySound("WantMore", mainFemaleActor, debugtext = "Foreplay Tease Orgasm", extraFacts = "theirs")
		endif

	elseif  FemaleIsVictim() && IsgettingPenetrated()
		;Penetrated Tell Male to Pull Out
		PlaySound("PullOut", mainFemaleActor, soundPriority = 2 , debugtext = "Penetrated Tell Male to Pull Out", extraFacts = "theirs")
	elseif IsFemdom() && IsgettingPenetrated()
		;Male Orgasm Soon Femdom
		PlaySound("MaleCloseNotice", mainFemaleActor, soundPriority = 1 , debugtext = "Male Orgasm Soon Femdom", extraFacts = "theirs")
	;Branch on the ACT, not on a penetration level the arm below has already
	;excluded: under IsgettingPenetrated(), CurrentPenetrationLvl() answers anal (3)
	;or vaginal (2) before it ever reaches its oral case, so both of its == 1 arms
	;were dead and this beat reached Variation A only (its other call site,
	;PossiblyAskForCumInSpecificLocation, sits under a VarB router that returns).
	;Oral first mirrors the dispatch chain, which also answers oral before the hole.
	;Only IsSuckingoffOther(): her mouth is on him, so "finish in my mouth" is a
	;coherent request. IsGettingSuckedoff() is the lead's OWN equipment being
	;serviced - that beat asks for nothing, and keeps its old fall-through.
	elseif !femaleisvictim() && IsSuckingoffOther()
		;Male Orgasm Soon Ask For Oral Cum
		PlaySound("AskForOralCum", mainFemaleActor, soundPriority = 1 , debugtext = "Male Orgasm Soon Ask For Oral Cum", actDir = OralDir(), actPlace = "oral", extraFacts = "theirs")
	elseif	!femaleisvictim() && IsgettingPenetrated()
		if Isintense()
			if CurrentPenetrationLvl() == 2
				;Male Orgasm Soon Ask For Vaginal Cum Intense
				PlaySound("TeaseMaleCloseToOrgasmSoft", mainFemaleActor, soundPriority = 1 , debugtext = "Male Orgasm Soon Ask For Vaginal Cum Intense", extraFacts = "theirs")
			elseif CurrentPenetrationLvl() == 3
				;Male Orgasm Soon Ask for Anal Cum Intense
				PlaySound("TeaseMaleCloseToOrgasmIntense", mainFemaleActor, soundPriority = 1 , debugtext = "Male Orgasm Soon Ask For Anal Cum Intense", extraFacts = "theirs")
			else
				;level 0: CurrentPenetrationLvl() answers 0 while she is stimulating
				;someone, which coincides with penetration. (Its other level-0 cause,
				;Primarystagelabel == "LDI", is dead - nothing ever assigns it.)
				;Without this the arm was entered and played nothing. debugtext == the
				;category, so no B remap - it falls through the alias/fallback ladder
				;like the A twin's neutral penetrated beat.
				PlaySound("TeaseMaleCloseToOrgasmIntense", mainFemaleActor, soundPriority = 1 , debugtext = "TeaseMaleCloseToOrgasmIntense", extraFacts = "theirs")
			EndIf
		else
			if CurrentPenetrationLvl() == 2
				;Male Orgasm Soon Ask For Vaginal Cum
				PlaySound("AskForVaginalCum", mainFemaleActor, soundPriority = 1 , debugtext = "Male Orgasm Soon Ask For Vaginal Cum", extraFacts = "theirs")
			elseif CurrentPenetrationLvl() == 3
				;Male Orgasm Soon Ask For Anal Cum
				PlaySound("AskForAnalCum", mainFemaleActor, soundPriority = 1 , debugtext = "Male Orgasm Soon Ask For Anal Cum", extraFacts = "theirs")
			else
				;level 0 under penetration - see the intense twin above
				PlaySound("TeaseMaleCloseToOrgasmSoft", mainFemaleActor, soundPriority = 1 , debugtext = "TeaseMaleCloseToOrgasmSoft", extraFacts = "theirs")
			EndIf
		endif
	elseif !femaleisvictim() && IsStimulatingOthers()
		;Foreplay Tease Orgasm
		PlaySound("WantMore", mainFemaleActor, soundPriority = 1 , debugtext = "Foreplay Tease Orgasm", extraFacts = "theirs")
	else
		PlayMoanonlyVarB()
	endif
	teasedClosetoorgasm = true

endfunction

Function ASLPlayFemaleOrgasmHype()
	if VoiceVariation == "B"
		ASLPlayFemaleOrgasmHypeVarB()
		return
	endif
	;skip commenting orgasm if orgasm in quick succession
	if MasterScript.GetTimeTotal() - timeOfLastRecordedFemaleOrgasm <= 8
		CommentedClosetoOrgasm = true

		return
	endif

	;-----------------------NOT INTENSE------------------

	if !ASLCurrentlyintense
		if IsSuckingoffOther()
			PlaySound("BlowjobRemarks", mainFemaleActor, debugtext = "BlowjobRemarks")
		elseif (IsStimulatingOthers() || IsGettingStimulated()) && !femaleisvictim() && !IsgettingPenetrated()
			PlaySound("ReadyToGetGoing", mainFemaleActor, debugtext = "ReadyToGetGoing", extraFacts = "mine")
		elseif partnerOrgasmCount > femaleRecordedOrgasmCount && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentWhenCloseToOrgasm && !FemaleIsVictim()
			PlaySound("MyTurnToCum", mainFemaleActor, soundPriority = 1 , debugtext = "MyTurnToCum", extraFacts = "mine")
		Elseif Utility.RandomFloat(0.0, 1.0) < ChanceToCommentWhenCloseToOrgasm  && CommentedClosetoOrgasm == false
			PlaySound("NearOrgasmExclamations", mainFemaleActor, soundPriority = 1 , debugtext = "NearOrgasmExclamations", extraFacts = "mine")
		else
			PlaySound("PenetrativeGrunts", mainFemaleActor, soundPriority = 1 , debugtext = "PenetrativeGrunts", extraFacts = "mine")
		endif
		;-----------------------INTENSE------------------
	elseif ASLcurrentlyIntense
		if IsSuckingoffOther()
			PlaySound("AppreciatePartner", mainFemaleActor, debugtext = "AppreciatePartner")
		elseIf IshugePP && IsgettingPenetrated() && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentWhenCloseToOrgasm
			PlaySound("SensitivePleasure", mainFemaleActor, soundPriority = 1 , debugtext = "SensitivePleasure", extraFacts = "mine")

		elseif IsgettingPenetrated() || IsGettingStimulated()

			If Utility.RandomFloat(0.0, 1.0) < ChanceToCommentWhenCloseToOrgasm && CommentedClosetoOrgasm == false
				PlaySound("NearOrgasmExclamations", mainFemaleActor, soundPriority = 1 , debugtext = "NearOrgasmExclamations", extraFacts = "mine")
			Else
				PlaySound("NearOrgasmNoises", mainFemaleActor, soundPriority = 1 , debugtext = "NearOrgasmNoises", extraFacts = "mine")
			EndIf
		endif
	endif
	printdebug("Allow Female Orgasm")
	CommentedClosetoOrgasm = true

EndFunction


Function ASLPlayFemaleOrgasmHypeVarB()
	;mouth on him: the oral pools, never a spoken line (the A twin does the same)
	if IsSuckingoffOther()
		PlayBlowjobVarB()
		return
	endif
	;said once per climax (the latch clears when she comes), and not within 8 s of
	;the last one. This runs on 45% of her sounds for as long as she stays close,
	;and without the latch the line replayed every time. The 8 s window only
	;waits: setting the latch there (the A twin does) would spend the line unsaid,
	;for good on a final stage, where she counts as close right after a climax.
	if CommentedClosetoOrgasm || MasterScript.GetTimeTotal() - timeOfLastRecordedFemaleOrgasm <= 8
		PlayMoanonlyVarB()
		return
	endif
	If IshugePP && ASLCurrentlyintense || IsGettingDoublePenetrated()
		;Orgasm Soon Comments Intense
		PlaySound("NearOrgasmExclamations", mainFemaleActor, soundPriority = 1 , debugtext = "Orgasm Soon Comments Intense", extraFacts = "mine")
	else
		;Orgasm Soon Comments
		PlaySound("ReadyToResume", mainFemaleActor, debugtext = "Orgasm Soon Comments", extraFacts = "mine")
	EndIf
	CommentedClosetoOrgasm = true

EndFunction


;HIS climax: her lines carry "theirs", his own (voiceActor = him, facts from his side) "mine"
function ASLHandlePartnerOrgasmReaction()
	if VoiceVariation == "B"
		ASLHandlePartnerOrgasmReactionVarB()
		return
	endif


	if partnerOrgasmCount > 1 && !femaleisvictim() && !IsSuckingoffOther() && Utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage
		PlaySound("InAwe", mainFemaleActor, soundPriority = 1 , debugtext = "InAwe", extraFacts = "theirs")
	endif

	;a chance to react to male orgasm

	if CurrentPenetrationLvl() == 1

		if AllowMaleVoice()
			PlaySound("JokeAfterOrgasm", mainFemaleActor, soundPriority = 2, waitForCompletion = false , debugtext = "JokeAfterOrgasm" , voiceActor = LastOrgasmedPartner(), extraFacts = "mine")
		endif

		;only when it landed in HER mouth: CurrentPenetrationLvl() reads 1 for a lead
		;being sucked too, and a woman climaxing on a futa lead spills nothing
		if locationOfLastPartnerOrgasm == 1
			PlaySound("CameInMouth", mainFemaleActor, soundPriority = 2 , debugtext = "CameInMouth", extraFacts = "theirs", actDir = "giv", actPlace = "oral")
		endif

	elseif IsCowgirl() || IsGivingAnalPenetration() || IsGivingVaginalPenetration()

		PlaySound("MaleOrgasmReactionSoft", mainFemaleActor, soundPriority = 2 , debugtext = "MaleOrgasmReactionSoft", extraFacts = "theirs")

	elseIf 	ASLCurrentlyintense && IsgettingPenetrated()

		;Chance for male comments
		if AllowMaleVoice()

			PlaySound("JokeAfterOrgasm", mainFemaleActor, soundPriority = 1 , debugtext = "JokeAfterOrgasm" , voiceActor = LastOrgasmedPartner(), extraFacts = "mine")
			Utility.Wait(Utility.RandomFloat(0.5, 1.0))
		endif

		if Utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage
			PlaySound("MaleOrgasmReactionIntense", mainFemaleActor, soundPriority = 2 , debugtext = "MaleOrgasmReactionIntense", extraFacts = "theirs")
		endif

	Elseif IsgettingPenetrated()
		if AllowMaleVoice()
			PlaySound("JokeAfterOrgasm", mainFemaleActor, soundPriority = 1,waitForCompletion = False , debugtext = "JokeAfterOrgasm" , voiceActor = LastOrgasmedPartner(), extraFacts = "mine")
			PlaySound("AfterOrgasmExclamations", mainFemaleActor, soundPriority = 2 , debugtext = "AfterOrgasmExclamations", extraFacts = "theirs")
			Utility.Wait(Utility.RandomFloat(0.5, 2.0))
		endif

		if Utility.RandomFloat(0.0, 1.0) <= 0.4
			if femaleisvictim()

				PlaySound("Unamused", mainFemaleActor, debugtext = "Unamused", extraFacts = "theirs")
			else

				PlaySound("MaleOrgasmReactionSoft", mainFemaleActor, soundPriority = 2, extraFacts = "theirs")
			endif
		endif
	EndIf


	ReacttoPartnerOrgasmNext = false


endfunction


function ASLHandlePartnerOrgasmReactionVarB()

	;Chance for male comments
	if AllowMaleVoice() && !MaleIsVictim()
		PlaySound("JokeAfterOrgasm", mainFemaleActor, soundPriority = 1 , debugtext = "JokeAfterOrgasm" ,waitForCompletion = False , voiceActor = LastOrgasmedPartner(), extraFacts = "mine")
	endif

	;Female Panting First
	PlayMoanonlyVarB()

	Utility.Wait(Utility.RandomFloat(0.5, 2.0))
	if IsSuckingoffOther()
		PlayBlowjobVarB()
	;locationOfLastPartnerOrgasm (CameInHole) is "did it land IN HER": her receiving
	;side only, and only from a partner with something to spill. The level this arm
	;used to test also counts her penetrating HIM.
	elseif Femaleisvictim() && locationOfLastPartnerOrgasm > 1
		;Male Orgasmed Inside Victim
		if (!ASLCurrentlyintense && Utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage) || (ASLCurrentlyintense || ishugePP) && Utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
			PlaySound("MaleOrgasmReactionSoft", mainFemaleActor, soundPriority = 2 , debugtext= "Male Orgasmed Inside Victim", extraFacts = "theirs")
		endif
	elseif (ASLCurrentlyintense || ishugePP) && Utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage
		if IsFemdom() && IsgettingPenetrated() && locationOfLastPartnerOrgasm > 0
			;Male Orgasmed Inside Femdom
			PlaySound("MaleOrgasmReactionIntense", mainFemaleActor, soundPriority = 2 , debugtext = "Male Orgasmed Inside Femdom", extraFacts = "theirs")
		elseif IsGivingAnalPenetration() || IsGivingVaginalPenetration()
			;Amused
			PlaySound("Amused", mainFemaleActor, soundPriority = 2 , debugtext = "Amused", extraFacts = "theirs")
		elseIf IsgettingPenetrated() && locationOfLastPartnerOrgasm > 0
			;Male Orgasmed Inside Intense
			PlaySound("MaleCloseAlready", mainFemaleActor, soundPriority = 2 , debugtext = "Male Orgasmed Inside Intense", extraFacts = "theirs")
		endif

	elseif !ASLCurrentlyintense && Utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage
		if femaleisvictim()
			;Penetrated Comments VIctim
			PlaySound("RefractoryPeriod", mainFemaleActor, debugtext = "Penetrated Comments VIctim", extraFacts = "theirs")
		elseif locationOfLastPartnerOrgasm > 0
			;Male Orgasmed Inside
			PlaySound("InsertionAnalSlow", mainFemaleActor, soundPriority = 2 , debugtext = "Male Orgasmed Inside", extraFacts = "theirs")
		else
			;a handjob, a titjob, her on top of him: nothing landed inside her
			PlaySound("Amused", mainFemaleActor, soundPriority = 2 , debugtext = "Amused", extraFacts = "theirs")
		endif
	else
		PlayMoanonlyVarB()
	EndIf

	ReacttoPartnerOrgasmNext = false

endfunction

;HER climax: every reaction line carries "mine". The blowjob branch stays fact-free:
;on the oral folders "mine" is her climax cry itself (PlayMouthBusyClimax), which
;must not come back as an after-orgasm line
Function ASLHandleFemaleOrgasmReaction()
	if VoiceVariation == "B"
		ASLHandleFemaleOrgasmReactionVarB()
		return
	endif

	;chance to react after orgasm

	if IsSuckingoffOther() ;blowjob always first because muffled by cock

		PlayBlowjob()

	elseif VoiceVariation == "A"

		if	ASLIsBroken() && mainMaleActor != None

			PlaySound("AfterOrgasmArouse", mainFemaleActor, soundPriority = 1 , debugtext="AfterOrgasmArouse", extraFacts = "mine")

		elseif (IsGivingAnalPenetration() || IsGivingVaginalPenetration() ) && mainMaleActor != None

			PlaySound("Amused", mainFemaleActor, soundPriority = 1 , debugtext="Amused", extraFacts = "mine")

		elseif ASLCurrentlyintense  && Utility.RandomFloat(0.0, 1.0) < chancetocommentonintensestage && mainMaleActor != None
			if IsCowgirl()
				PlaySound("Amused", mainFemaleActor, soundPriority = 1 , debugtext="Amused", extraFacts = "mine")
			else
				PlaySound("AskForPacingBreak", mainFemaleActor, soundPriority = 1 , debugtext="AskForPacingBreak", extraFacts = "mine")
			endif
		elseif !ASLCurrentlyintense && Utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage && mainMaleActor != None

			PlaySound("AfterOrgasmRemarks", mainFemaleActor, soundPriority = 1 , debugtext="AfterOrgasmRemarks", extraFacts = "mine")
		else
			PlaySound("AfterOrgasmExclamations", mainFemaleActor, soundPriority = 1 , debugtext="AfterOrgasmExclamations", extraFacts = "mine")
		endif

	else
		if	ASLIsBroken()

			PlaySound("AfterOrgasmArouse", mainFemaleActor, soundPriority = 1 , debugtext="AfterOrgasmArouse", extraFacts = "mine")
		elseif IsFemdom() && Utility.RandomFloat(0.0, 1.0) < ChanceToCommentononAttackingStage

			PlaySound("Amused", mainFemaleActor, soundPriority = 1 , debugtext="Amused", extraFacts = "mine")

		elseif !ASLCurrentlyintense && Utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage

			PlaySound("AfterOrgasmRemarks", mainFemaleActor, soundPriority = 1 , debugtext="AfterOrgasmRemarks", extraFacts = "mine")

		else
			PlaySound("AfterOrgasmExclamations", mainFemaleActor, soundPriority = 1 , debugtext="AfterOrgasmExclamations", extraFacts = "mine")
		endif
	endif

	If mainMaleActor != None && Utility.RandomFloat(0.0, 1.0) < 0.5 && !FemaleIsVictim()  && !ASLCurrentlyintense
		If !FePartnerIsSatisfied() && IsgettingPenetrated()
			Utility.Wait(Utility.RandomFloat(1.0, 2.0))

			PlaySound("WantMore", mainFemaleActor, soundPriority = 1 , debugtext = "WantMore", extraFacts = "mine")
		else

			PlaySound("Satisfied", mainFemaleActor, soundPriority = 1 , debugtext = "Satisfied", extraFacts = "mine")
		EndIf
	EndIf

	ReacttoFemaleOrgasmNext = false


endfunction

Function ASLHandleFemaleOrgasmReactionVarB()

	;chance to react after orgasm - mirror the Variation-A path's guarantee: the B
	;reaction must always voice ONE after-orgasm line. The A twin falls through to
	;AfterOrgasmExclamations so it never goes silent; the old B body only reacted when
	;CurrentPenetrationLvl() >= 2 AND a probability roll passed (with no else), so oral /
	;foreplay climaxes and unlucky rolls played nothing - the "no after-orgasm" report.
	;Both partitions collapse to the two folders every B pack ships (After Orgasm
	;Comments [Intense]); the femdom / non-intense cases folded into the base line.
	if IsSuckingoffOther() ;blowjob always first because muffled by cock

		PlayBlowjobVarB()

	elseif ASLIsBroken() || ASLCurrentlyintense || isHugePP || timesGaped > 8
		;After Orgasm Comments Intense
		PlaySound("AskForPacingBreak", mainFemaleActor, soundPriority = 1 , debugtext="After Orgasm Comments Intense", extraFacts = "mine")
		timeOfLastAfterOrgasmReaction = MasterScript.GetTimeTotal()
	else
		;After Orgasm Comments (guaranteed base line)
		PlaySound("AfterOrgasmRemarks", mainFemaleActor, soundPriority = 1 , debugtext="After Orgasm Comments", extraFacts = "mine")
		timeOfLastAfterOrgasmReaction = MasterScript.GetTimeTotal()
	endif

	ReacttoFemaleOrgasmNext = false


endfunction


;The yelps here carry their B names (KneeJerk / KneeJerk Intense, Panting) as
;debugtext, like the instant orgasm reactions do: with the A name repeated there
;was nothing for PlaySound's B remap to swap in, and a B or D pack answered every
;penetration start in the stock voice. Same faces as the A names.
Function ASLPlayStageTransition()

	if currentStage >= 3
		ShouldInitialize = true
	endif

	if IsgettingPenetrated()
		timesGaped += 1
	endif

	Utility.Wait(Utility.RandomFloat(0.5, 1.0)) ; wait up to 1 second for transition to complete before playing voice

	;voice.mouthbusymoanonly quiets HER only: her spoken comments in the ladder below are
	;skipped (herquiet), while the partners' transition lines, the insertion sound and
	;the cum-leak cleanup still run. voice.moanonly keeps its own short branch: males are
	;silent under it anyway. Her gasps and her panting are open-mouthed, so with her
	;mouth busy they are skipped too: her moan-only beat comes later in the same update
	bool herquiet = MoanOnly != 1 && QuietNow()
	if MoanOnly == 1
		if !PreviousStageHasPenetration() && IsgettingPenetrated()
			PlaySound("PullOutGape", mainFemaleActor, soundPriority = 2, waitForCompletion = false , debugtext="PullOutGape")
			if ishugepp

				PlaySound("AfterGape", mainFemaleActor, soundPriority = 2 , debugtext = "KneeJerk Intense")
			else
				PlaySound("Oh", mainFemaleActor, soundPriority = 2 , debugtext = "KneeJerk")
			endif
			Utility.Wait(Utility.RandomFloat(0.5, 1.0))
		endif
		return
	elseif HasDeviousGag(mainFemaleActor)
		if EnableDDGagVoice == 1
			PlayGaggedSound()
		endif
		;male fucking somemore  from ending
	elseif	!IsEnding() && PrevEndingLabel == "ENO" && MainMaleCanControl() && timesGaped > 0

		if !herquiet
			PlaySound("Oh", mainFemaleActor, soundPriority = 2 , SkipWait = true , debugtext="KneeJerk")
			Utility.Wait(Utility.RandomFloat(0.5, 1.5))
			if voicevariation != "B"
				PlaySound("NoticeMaleWantsMore", mainFemaleActor, soundPriority = 1 , debugtext="NoticeMaleWantsMore")
			endif
		endif
		if !MainFemaleisBurstingAtSeams()
			ASLRemoveThickCumleak()
		endif

		;-------------Transition from no penetration to penetration----------------------
	elseif !PreviousStageHasPenetration() && IsgettingPenetrated()
		printdebug("Stage Transition - No Penetration to Penetration")
		PlaySound("PullOutGape", mainFemaleActor, soundPriority = 2, waitForCompletion = false , debugtext="PullOutGape")

		if !herquiet
			if ishugepp

				PlaySound("AfterGape", mainFemaleActor, soundPriority = 2 , debugtext = "KneeJerk Intense")
			else
				PlaySound("Oh", mainFemaleActor, soundPriority = 2 , debugtext = "KneeJerk")
			endif
		endif
		Utility.Wait(Utility.RandomFloat(0.5, 1.0))


		if AllowMaleVoice()
			PlaySound("StrugglingEarly", mainFemaleActor, soundPriority = 2, debugtext="StrugglingEarly" , voiceActor = PickSpeakingMale())
		endif

		IF !herquiet && !IsSuckingoffOther() && Utility.RandomFloat(0.0, 1.0) < chancetocommentonnonintensestage
			if IsFemdom() && !ishugepp

				PlaySound("Amused", mainFemaleActor, soundPriority = 1 , debugtext="Amused")
			elseif ASLCurrentlyintense || ishugePP

				if VoiceVariation == "B" && femaleisvictim()
					;a victim reaches this arm too (her own test is the next elseif)
					PlaySound("TeaseAggressivePartner", mainFemaleActor, debugtext="Penetrated Comments Victim Intense")
				else
					PlaySound("TeaseAggressivePartner", mainFemaleActor, debugtext="Penetrated Comments Intense")
				endif

			elseif femaleisvictim() && Utility.RandomFloat(0.0, 1.0) < 0.5

				PlaySound("Unamused", mainFemaleActor, debugtext="Penetrated Comments VIctim")
			;the hole from the resolver the place fact uses (PPA's site over the labels),
			;so an anal-labelled animation he runs in her pussy no longer draws an
			;anal-entry line with a "vaginal" fact
			elseif PenetrationHoleLvl() == 3
				;B-name wired so the remap can reach a pack's insertion folders (the
				;ladder rungs Insertion Anal/Vaginal Comments -> Penetrated Comments
				;and the expression arms already existed - only this debugtext didn't)
				PlaySound("InsertionAnalSlow", mainFemaleActor, soundPriority = 1 , debugtext="Insertion Anal Comments")

			else

				PlaySound("InsertionGeneric", mainFemaleActor,  soundPriority = 1 , debugtext="Insertion Vaginal Comments")
			endif

		endif

		;------------maintain Fast Penetration during Transition----------------
	elseif ASLpreviouslyintense && ASLCurrentlyintense
		printdebug(" Stage Transition - Maintain Intensity")

		if AllowMaleVoice()
			PlaySound("Aggressive", mainFemaleActor, soundPriority = 2, debugtext="Aggressive"  , voiceActor = PickSpeakingMale())
		endif

		if !herquiet && !Femaleisvictim() && !IsSuckingoffOther() && IsgettingPenetrated() && Utility.randomfloat(0.0,1.0) < chancetocommentonintensestage
			if VoiceVariation == "B"
				;no B folder for the A beat; gated so an A pack keeps its "inawe" face
				PlaySound("InAwe", mainFemaleActor, soundPriority = 1 , debugtext="Penetrated Comments Intense" )
			else
				PlaySound("InAwe", mainFemaleActor, soundPriority = 1 , debugtext="InAwe" )
			endif
		endif
		;------------------Transition from Slow Penetration to Fast Penetration-----------------
	elseif !ASLpreviouslyintense && PreviousStageHasPenetration() && ASLcurrentlyintense && IsgettingPenetrated()

		if AllowMaleVoice()
			PlaySound("StrugglingSubtle", mainFemaleActor, soundPriority = 2 , waitForCompletion = false, debugtext="StrugglingSubtle"  , voiceActor = PickSpeakingMale())

		endif


		if ishugepp || IsGettingDoublePenetrated()

			if !herquiet
				PlaySound("AfterGape", mainFemaleActor, soundPriority = 2 , debugtext="KneeJerk Intense")
			endif

		elseif !FemaleIsVictim()

			if !herquiet && Utility.randomfloat(0.0,1.0) < chancetocommentonintensestage
				;B-name wired: the slow->fast transition comment (ladder rung
				;Intense Transition Comments -> Penetrated Comments Intense existed)
				PlaySound("MaleHalfwayIntense", mainFemaleActor, soundPriority = 1 , debugtext="Intense Transition Comments")
			endif
		else

			if AllowMaleVoice()
				PlaySound("Aggressive", mainFemaleActor, soundPriority = 2 , debugtext = "Aggressive" , voiceActor = PickSpeakingMale())
			endif

			IF !herquiet && Utility.randomfloat(0.0,1.0) < chancetocommentonintensestage
				Utility.Wait(Utility.RandomFloat(0.5, 1.5))
				if VoiceVariation == "B"
					;victim arm: the B victim pool (gated, its face differs from the A one)
					PlaySound("TeaseAggressivePartner", mainFemaleActor, soundPriority = 1 , debugtext = "Penetrated Comments Victim Intense")
				else
					PlaySound("TeaseAggressivePartner", mainFemaleActor, soundPriority = 1 , debugtext = "TeaseAggressivePartner")
				endif
			endif

		endif

		;----------------------------if non intense after intense penetrative action--------------
	elseif	ASLpreviouslyintense && !ASLcurrentlyIntense
		printdebug(" Stage Transition - Non Intense to Intense")
		if !herquiet
			PlaySound("AfterOrgasmExclamations", mainFemaleActor, soundPriority = 1 , debugtext = "Panting")
		endif

	endif

endfunction


Function ASLMakeGreetingToMalePartner()

	Bool partnerLoaded = mainMaleEnjoyment > 50

	If hoursSinceLastSex < 5.0
		Return
	EndIf

	if partnerLoaded
		PlaySound("GreetLoadedFamiliar", mainFemaleActor, debugtext = "GreetLoadedFamiliar")
	else
		PlaySound("GreetFamiliar", mainFemaleActor, debugtext = "GreetFamiliar")
	endif

EndFunction

Function ASLAddOrgasmSSquirt()
	;SLO VE: dropped - sr_fillherup squirt armor (cum shaders are not part of SLO VE)
endfunction

Function ASLRemoveOrgasmSSquirt()
	;SLO VE: dropped - sr_fillherup squirt armor (cum shaders are not part of SLO VE)
endfunction

Function ASLAddThickCumleak()
	;SLO VE: dropped - sr_fillherup thick cum leak armor (cum shaders are not part of SLO VE)
endfunction

Function ASLRemoveThickCumleak()
	;SLO VE: dropped - sr_fillherup thick cum leak armor (cum shaders are not part of SLO VE)
endfunction

Function ASLAddCumPool()
	;SLO VE: dropped - sr_fillherup cum pool armor (cum shaders are not part of SLO VE)
endfunction

Function ASLRemoveCumPool()
	;SLO VE: dropped - sr_fillherup cum pool armor (cum shaders are not part of SLO VE)
endfunction

bool function ASLIsBroken()
	;broken willpower (SLOVE_Resistance) gates the broken voice lines, but only
	;when enablebrokenstatus is on - otherwise the broken FACE still shows while
	;the voice stays normal. Read through the Director (firewall-clean).
	return enablebrokenstatus == 1 && MasterScript.IsBroken(mainFemaleActor)
endfunction


Bool Function MainFemaleisBurstingAtSeams()
	return false ;SLO VE: dropped - sr_fillherup inflation check
endfunction

Bool function femaleCloseToOrgasm()

	;SLO VE: entry gate = high SLSO enjoyment OR an authored HentaiRim intense tag on the
	;climax (final) stage - the tag fallback covers setups where SLSO never feeds the
	;thread enjoyment meter (enjoyment stays 0). CommentedClosetoOrgasm is an INTERNAL
	;latch set INSIDE the hype path; gating entry on it deadlocked the whole branch (it
	;can only be set true after this already returned true), so it must NOT appear here.
	;Victim gate kept (was VictimPCCanOrgasm()=true && Femaleisvictim()).
	if Femaleisvictim()
		return false
	endif
	return mainFemaleEnjoyment >= FemaleOrgasmHypeEnjoyment || (ASLCurrentlyintense && IsfinalStage())

endfunction

Bool function HasSchlong(Actor char)
	if !char
		return false
	endif
	if sexlab.GetGender(char) > 1 ;creature - the TNG branch below returns true for anything not gender 1, which included dogs
		return false
	endif
	if (schlongfaction)
		return char.isinfaction(schlongfaction)
	elseif (TNG_Gentlewoman)
		;GetSexTier, not GetGender: P+ reports a futa as female here, so the
		;gender test would drop a schlonged futa out of male detection entirely
		if MasterScript.GetSexTier(char) == 1 && !char.HasKeyword(TNG_Gentlewoman)
			return false ; Female
		else
			return true ; Male or Futa
		endif
	else
		return MasterScript.GetSexTier(char) == 0
	endif
endfunction

Bool Function HasDeviousGag(Actor char)
	return MasterScript.IsWearingGag(char)
endfunction

Bool Function AllowMaleVoice()

	;moanonly suppresses ALL male spoken lines: the male voice set is speech-only
	;(no grunt/breath categories - see SLOVE_VoiceCategories.AllMaleCategories), so
	;there is no "male moan" to fall back to. moanonly = males stay quiet.
	if EnableMaleVoice != 1 || moanonly == 1
		return false
	endif

	;fallback partners (creatures) have no human voice
	if !mainMaleIsVoiced
		return false
	endif

	;chance gate, rolled fresh on every call: this answers "does he comment right
	;NOW", not "is male voice enabled"
	return Utility.RandomFloat(0.0, 1.0) <= ChanceForMaleToComment

endfunction

;CurrentPenetrationLvl's penetration branch: 3 anal (DP counts as anal, as it
;always did), 2 vaginal, 1 when PPA says the penis is in a mouth instead. The label
;answer is the fallback for a hand site or nothing measured.
Int Function PenetrationHoleLvl()
	String labelPlace = "vaginal"
	if IsGettingAnallyPenetrated() || IsGivingAnalPenetration()
		labelPlace = "anal"
	endif
	String dir = "rcv"
	if !IsgettingPenetrated()
		dir = "giv"
	endif
	String place = PPAPlace(labelPlace, dir, true) ;peek: the line's fact read advances the rule
	if place == "anal" || place == "dp"
		return 3
	elseif place == "vaginal"
		return 2
	elseif place == "oral"
		return 1
	endif
	if labelPlace == "anal"
		return 3
	endif
	return 2
EndFunction

Int Function CurrentPenetrationLvl()

	if Primarystagelabel == "LDI" || IsStimulatingOthers()
		return 0
	elseif IsgettingPenetrated() || IsGivingAnalPenetration() || IsGivingVaginalPenetration()
		;the hole from the SAME resolver the facts use (PPAPlace: PPA's site when it
		;names one, the labels otherwise), so the category a penetration or cum beat
		;dispatches on and the place fact on its line can never name different holes
		;- they did whenever PPA and the labels disagreed ("Ask For Vaginal Cum" with
		;an "anal" fact)
		return PenetrationHoleLvl()
	elseif IsSuckingoffOther() || IsGettingSuckedoff()
		return 1
	elseif IsEnding() && (PreviouslyIsSuckingoffOther())
		return 1
	elseif IsEnding() && PreviouslyIsGettingAnallyPenetrated()
		return 3
	elseif IsEnding() && PreviouslyIsGettingVaginallyPenetrated()
		return 2
	else
		return 0
	endif


EndFunction

Bool Function IsUnconcious()
	if	Sexlab.GetGender(mainMaleActor) > 1
		return false
	elseif (MasterScript.HasSceneTag("faint") || MasterScript.HasSceneTag("sleep") || MasterScript.HasSceneTag("sleeping") || MasterScript.HasSceneTag("necro") || MasterScript.HasSceneTag("unconscious"))
		Return true
	else
		return false
	endif
endfunction

;Which actor is the passive necro/faint target. The SexLab victim flag is the primary
;signal, but many necro triggers (incl. the FunnyBizness necro pack) start the scene
;WITHOUT flagging a submissive at all - GetSubmissive then reads false for the corpse and
;the whole gate leaks. When nothing is flagged, fall back to Hentairim's original rule:
;the passive target is scene position 0. Gated on an empty submissive list so a normally
;victim-flagged scene keeps trusting the flag (there an aggressor may legitimately be at
;position 0). Engine state (IsDead/IsUnconscious) is unusable here - these targets are
;live actors merely posed as dead - so tags/position are the only reliable signal.
Bool Function NecroTargetByPosition(Actor a)
	if MasterScript.HasSubmissives()
		return false
	endif
	return MasterScript.GetPositionIdx(a) == 0
EndFunction


Bool Function MainMaleCanControl()
	;cowgirl femdom and non forced blowjob -> false
	if (MasterScript.HasSceneTag("Cowgirl") || MasterScript.HasSceneTag("femdom") || MasterScript.HasSceneTag("Amazon") || (IsSuckingoffOther() && !MasterScript.HasSceneTag("Forced")))  && ActorsInPlay[0] == mainFemaleActor

		return false
	else
		return true
	endif
endfunction

Bool Function Isintense()
	return ASLCurrentlyintense
endfunction

Bool Function IsEnding()
	return EndingLabel == "ENI" || EndingLabel == "ENO"
endfunction

Bool Function IsGivingAnalPenetration()
	return PenisActionLabel == "FDA" || PenisActionLabel == "SDA"
endfunction

Bool Function IsGivingVaginalPenetration()
	return PenisActionLabel =="FDV" || PenisActionLabel == "SDV"
endfunction

Bool Function IsgettingPenetrated()
	return IsGettingAnallyPenetrated() || IsGettingVaginallyPenetrated()
endfunction

Bool Function IsGettingDoublePenetrated()

	return PenetrationLabel == "SDP" || PenetrationLabel == "FDP"
endfunction

Bool Function IsGettingVaginallyPenetrated()
	return PenetrationLabel == "SVP" || PenetrationLabel == "FVP" || PenetrationLabel == "SCG" || PenetrationLabel == "FCG" || PenetrationLabel == "SDP" || PenetrationLabel == "FDP"
endfunction

Bool Function PreviouslyIsGettingVaginallyPenetrated()
	return PrevPenetrationLabel == "SVP" || PrevPenetrationLabel == "FVP" || PrevPenetrationLabel == "SCG" || PrevPenetrationLabel == "FCG" || PrevPenetrationLabel == "SDP" || PrevPenetrationLabel == "FDP"
endfunction

Bool Function IsGettingAnallyPenetrated()
	return PenetrationLabel == "SAP" || PenetrationLabel == "FAP"  || PenetrationLabel == "SAC" || PenetrationLabel == "FAC" || PenetrationLabel == "SDP" || PenetrationLabel == "FDP"
endfunction

Bool Function PreviouslyIsGettingAnallyPenetrated()
	return PrevPenetrationLabel == "SAP" || PrevPenetrationLabel == "FAP"  || PrevPenetrationLabel == "SAC" || PrevPenetrationLabel == "FAC" || PrevPenetrationLabel == "SDP" || PrevPenetrationLabel == "FDP"
endfunction

Bool Function IsGettingInsertedBig()
	return Stimulationlabel == "BST"
endfunction

;Can the lead be on the receiving end of a penis act at all - a schlong or a
;strap-on to suck, rub or stroke? Tag data occasionally gives a woman with neither
;a penis label (SLSB conversions are not perfect; the physics overlay did too) -
;without this the dispatch sent her to blowjob categories and the facts said
;"rcv strapon oral". Such a label counts as plain stimulation instead (the stage's
;SST label, when it has one). One cached read per scene (LeadImplement).
Bool Function LeadHasImplement()
	return LeadImplement() != ""
endfunction

Bool Function IsGettingSuckedoff()
	return (PenisActionLabel == "SMF" ||  PenisActionLabel == "FMF") && LeadHasImplement()
endfunction

;--- the RECEIVING side of PenisActionLabel ------------------------------------
;The lead's own equipment being serviced, as opposed to the IsGiving*/IsSucking*
;predicates above. Label only: nothing checks that the lead HAS anything, so the
;implement these produce is LeadImplement() - cock when schlonged, else strapon.
Bool Function IsGettingHandjobbed()
	return (PenisActionLabel == "SHJ" || PenisActionLabel == "FHJ") && LeadHasImplement()
endfunction

Bool Function IsGettingTitfucked()
	return (PenisActionLabel == "STF" || PenisActionLabel == "FTF") && LeadHasImplement()
endfunction

Bool Function IsGettingFootjobbed()
	return (PenisActionLabel == "SFJ" || PenisActionLabel == "FFJ") && LeadHasImplement()
endfunction

Bool Function IsGettingStimulated()
	return Stimulationlabel == "SST" ||  Stimulationlabel == "FST"
endfunction

Bool Function IsSuckingoffOther()
	return OralLabel == "SBJ" ||  OralLabel == "FBJ"
endfunction

Bool Function PreviouslyIsSuckingoffOther()
	return PrevOralLabel == "SBJ" ||  PrevOralLabel == "FBJ"
endfunction

Bool Function IsCowgirl()
	return (PenetrationLabel == "SCG" ||  PenetrationLabel == "FCG" ||  PenetrationLabel == "SAC" ||  PenetrationLabel == "FAC") && !femaleisvictim()
endfunction

Bool Function IsKissing()
	return OralLabel == "KIS"
endfunction

;the scene-level tests behind IsFemdom(): a "Femdom" tag (or the forced-cowgirl
;shape with her in slot 0), or her inside / intensely working on him. Both
;describe the SCENE, not her - PartnerLeadsScene() says whose it is.
Bool Function IsFemdomScene()
	if MasterScript.HasSceneTag("Femdom") || (PCPosition == 0 && MasterScript.HasSceneTag("Cowgirl") && MasterScript.HasSceneTag("Forced"))
		return true
	endif
	return IsGivingAnalPenetration() || IsGivingOthersIntenseStimulation || IsGivingVaginalPenetration()
EndFunction

;for Femdom or penetrating others: SHE is the dominant one in the scene
Bool Function IsFemdom()
	if femaleisvictim()
		return false
	endif
	return IsFemdomScene() && !PartnerLeadsScene()
EndFunction

;True when the dominant-female scene is the PARTNER's, not hers. IsFemdomScene()'s
;two tests name no actor: a "Femdom" tag with a woman or futa partner has two
;candidates, and a giving penetration label says who is inside whom, not who is
;on top - a partner riding a futa lead used to read "dom" for her, and so did a
;futa partner inside her under a Femdom tag. Settled from the partner's side:
;- his submissive flag ends it: she leads whatever the posture (a per-actor
;  flag, unlike the tags; hers is FemaleIsVictim's business and is asked first)
;- she is inside him: his to lead only if HIS label says he rides. Authored SLSB
;  data - the physics overlay keeps a cowgirl code from the tags but never
;  invents one, so an untagged scene cannot report a rider and keeps her "dom"
;- a woman or futa is inside her and she is not riding: the Femdom tag, if the
;  scene has one, describes the partner. A man can never be the fem in it
;Slot order is a signal in ONE direction only. SexLab sorts females first, so a
;female lead sits in slot 0 whatever the posture - "giving from slot 0" says
;nothing and would strip "dom" from nearly every scene where she pegs a man. But
;she lands in slot 1 only when SexLab cast her in the male role of a mixed scene,
;and SLSB femdom scenes put the dominant woman in position A: so under a Femdom
;tag with a woman/futa partner in slot 0 and the lead elsewhere, the scene is the
;partner's. That settles the non-penetrative stages (licking, hands, kissing,
;lead-in) the two tests above cannot reach, which used to fall to "dom".
Bool Function PartnerLeadsScene()
	if mainMaleActor == None || MasterScript.IsSubmissive(mainMaleActor)
		return false
	elseif IsGivingAnalPenetration() || IsGivingVaginalPenetration()
		return MasterScript.IsCowgirl(mainMaleActor)
	elseif IsgettingPenetrated() && !IsCowgirl() && (Sexlab.GetGender(mainMaleActor) % 2) == 1
		;odd SexLab genders are the female-bodied ones (1 woman/futa, 3 female creature)
		return MasterScript.HasSceneTag("Femdom")
	elseif !IsgettingPenetrated() && (Sexlab.GetGender(mainMaleActor) % 2) == 1 && MasterScript.HasSceneTag("Femdom")
		;non-penetrative stage under a Femdom tag with a woman/futa partner: the one
		;direction slot order speaks in (see above) - the partner holds position A and
		;the lead was cast elsewhere, so the tag is the partner's
		return ActorsInPlay.Find(mainMaleActor) == 0 && ActorsInPlay.Find(mainFemaleActor) > 0
	endif
	return false
EndFunction


Bool Function IsCunnilingus()
	return OralLabel == "CUN"
endfunction

;True while the PC performs a rimjob. There is no live physics signal for it (the P+
;detector geometry knows crotches, not anuses), so this is authored-data driven:
;an explicit per-actor RIM oral code wins outright; otherwise a rim-tagged SCENE
;("rimjob"/"rimming"/"anilingus" - Billyy's SLSB sets use "rimjob") plus a mouth-busy
;oral label on the PC (CUN, or the converted DB's KIS stand-in) counts as rimming.
;Label checks are internal (cheap) and short-circuit the HasSceneTag externals.
Bool Function IsRimming()
	if OralLabel == "RIM"
		return true
	endif
	return (OralLabel == "CUN" || OralLabel == "KIS") && IsRimSceneTagged()
endfunction

;Her own mouth is on someone (blowjob, cunnilingus, rimjob), by her oral label alone: the
;label the Director set at the stage change, live contact included. The same label
;picks her wordless pool. Not kissing, not being licked or sucked.
Bool Function MouthBusy()
	return IsSuckingoffOther() || IsCunnilingus() || IsRimming()
EndFunction

;Is the PC wordless right now? voice.moanonly, or voice.mouthbusymoanonly while her
;mouth is busy. Her lines only: AllowMaleVoice still asks moanonly alone, so with
;the mouth-busy option her partners go on talking.
Bool Function QuietNow()
	return MoanOnly == 1 || (MouthBusyMoanOnly == 1 && MouthBusy())
EndFunction

Bool Function IsRimSceneTagged()
	return MasterScript.HasSceneTag("Rimjob") || MasterScript.HasSceneTag("Rimming") || MasterScript.HasSceneTag("Anilingus")
endfunction

Bool Function PreviousStageHasPenetration()
	return PreviouslyIsGettingAnallyPenetrated() || PreviouslyIsGettingVaginallyPenetrated()
endfunction

Bool Function IsStimulatingOthers()

	return isTitfuckOthers || isHandjobOthers || IsFootjobOthers || IsCunnilingus()

endfunction

Function PrintDebug(string Contents = "")
	if EnablePrintDebug == 1
		SLOVE_Log.WriteLog("SLO VE Voice : " + Contents, 0)
	endif
endfunction

String Stimulationlabel
String PenisActionLabel
string OralLabel
string EndingLabel
string PenetrationLabel
String PrevStimulationlabel
String PrevPenisActionLabel
string PrevOralLabel
string PrevEndingLabel
string PrevPenetrationLabel
string Labelsconcat
Bool isTitfuckOthers = false
Bool isHandjobOthers = false
Bool IsFootjobOthers = false
Bool IsGivingOthersIntenseStimulation = false

Float  DirectorLastLabelTime


Function UpdateLabels(int actorpos = 0)

	PrevStimulationlabel = Stimulationlabel
	PrevPenisActionLabel = PenisActionLabel
	PrevOralLabel = OralLabel
	PrevEndingLabel = EndingLabel
	PrevPenetrationLabel = PenetrationLabel

	;SLO VE: dropped - SFXTag lookup (SFX module is v2)

	Stimulationlabel = MasterScript.GetStimulationlabel(mainFemaleActor)
	PenisActionLabel  = MasterScript.GetPenisActionLabel(mainFemaleActor)
	OralLabel  = MasterScript.GetOralLabel(mainFemaleActor)
	EndingLabel  = MasterScript.GetEndingLabel(mainFemaleActor)
	PenetrationLabel = MasterScript.GetPenetrationLabel(mainFemaleActor)

	Labelsconcat = "1" +Stimulationlabel + "1" + PenisActionLabel + "1" + OralLabel + "1" + PenetrationLabel + "1" + EndingLabel

	PrintDebug("Stimulationlabel :" + Stimulationlabel + ", PenisActionLabel :" +  PenisActionLabel  + ", OralLabel :" +  OralLabel  + ", PenetrationLabel :" +  PenetrationLabel  + ", EndingLabel :" +  EndingLabel)
	PrintDebug("PrevStimulationlabel :" + PrevStimulationlabel + ", PrevPenisActionLabel :" +  PrevPenisActionLabel  + ", PrevOralLabel :" +  PrevOralLabel  + ", PrevPenetrationLabel :" +  PrevPenetrationLabel  + ", PrevEndingLabel :" +  PrevEndingLabel)

	;find NPC getting tit fucked
	int counter = 0
	string Result
	isTitfuckOthers = false
	isHandjobOthers = false
	IsFootjobOthers = false
	IsGivingOthersIntenseStimulation = false

	while counter < ActorsInPlay.length && PCPosition == 0
		if counter != Actorpos ;ignore PC position
			Result = MasterScript.GetPenisActionLabelAtPos(counter)

			if Result == "STF"
				isTitfuckOthers = true
				printdebug("isTitfuckOthers TRUE")
			elseif Result == "FTF"
				isTitfuckOthers = true
				IsGivingOthersIntenseStimulation = true
				printdebug("isTitfuckOthers TRUE")
				printdebug("IsGivingOthersIntenseStimulation TRUE")
			elseif Result == "SHJ"
				isHandjobOthers = true
				printdebug("isHandjobOthers TRUE")
			elseif Result == "FHJ"
				isHandjobOthers = true
				IsGivingOthersIntenseStimulation = true

				printdebug("isHandjobOthers TRUE")
				printdebug("IsGivingOthersIntenseStimulation TRUE")
			elseif Result == "SFJ"
				IsFootjobOthers = true
				printdebug("IsFootjobOthers TRUE")
			elseif Result == "FFJ"
				IsFootjobOthers = true
				IsGivingOthersIntenseStimulation = true
				printdebug("IsFootjobOthers TRUE")
				printdebug("IsGivingOthersIntenseStimulation TRUE")
			endif
		endif
		counter += 1
	endwhile

endfunction

float function NextUpdateInterval()

	;the silence after one of the PC's lines before her next (voice.pcmoan*interval;
	;the shipped intense pair is faster than calm, but not rapid-fire). Floored at
	;0.4 s, the shortest gap this ever shipped with (0.1 was rapid-fire, and this
	;value re-arms the update loop). A longest below the shortest gives the shortest.
	float shortest = pcmoanmininterval
	float longest = pcmoanmaxinterval
	if ASLcurrentlyIntense
		shortest = pcmoanintensemininterval
		longest = pcmoanintensemaxinterval
	endif
	if shortest < 0.4
		shortest = 0.4
	endif
	if longest <= shortest
		return shortest
	endif
	return Utility.RandomFloat(shortest, longest)

endfunction

Function PlayGaggedSound()

	;Gagged voice: request the pack's own Gagged Grunt folders. A Variation-B pack
	;routes these through its per-pack gag slot (id "<Pack>Gag" in SLOVE_zpack_*.toml,
	;fallback = "F1gag"), so a gagged actor grunts in her own voice. Stock/other slots
	;lack those folders, so they fall to the shared F1gag -> GagMoan muffled pool -
	;never a clear line either way. Intensity picks the harder grunt.
	if ASLCurrentlyintense
		PlaySound("Gagged Grunt Intense", mainFemaleActor, debugtext = "Gagged Grunt Intense")
	else
		PlaySound("Gagged Grunt", mainFemaleActor, debugtext = "Gagged Grunt")
	endif

endfunction

Function ChangeHentaiExpression(String Scenario)
	;voices-to-expressions sync: SLOVE_Expressions reads this key every pass
	SLOVE_Utils.SetHentaiScenario(Scenario)

EndFunction

Function ChangePCExpressions(String debugtext = "")
	if debugtext =="Oh" || debugtext =="KneeJerk" || (debugtext == "DefaultMaleOrgasm" && !ishugePP)
		ChangeHentaiExpression("kneejerk")
	elseif debugtext =="SurprisedByMaleOrgasm" || debugtext =="AfterGape" || debugtext =="KneeJerk Intense" || (debugtext =="DefaultMaleOrgasm" && ishugePP)
		ChangeHentaiExpression("hugeppgape")
	elseif debugtext == "InsertionAnalSlow" || debugtext == "InsertionGeneric" || debugtext == "Insertion Vaginal Comments" || debugtext == "Insertion Anal Comments"
		ChangeHentaiExpression("initialinsertioncomments")
	elseif debugtext == "WantMore" || debugtext == "AskForAnalCum" || debugtext == "AskForVaginalCum" || debugtext == "AskForOralCum" || debugtext == "Ending Broken" || debugtext == "Broken Begging" || debugtext == "Male Orgasm Soon Ask For Oral Cum" || debugtext == "Male Orgasm Soon Femdom"
		ChangeHentaiExpression("wantmore")
	elseif debugtext =="FemaleOrgasm"
		ChangeHentaiExpression("orgasm")
	elseif debugtext =="MaleOrgasmReactionSoft" || debugtext =="Penetrated Anal Comments" || debugtext =="Penetrated Comments" || debugtext =="Penetrated Broken Comments"
		ChangeHentaiExpression("penetrationcomments")
	elseif debugtext =="MaleOrgasmReactionIntense"  || debugtext =="MaleHalfwayIntense" || debugtext =="Penetrated Anal Comments Intense" || debugtext =="Penetrated Comments Intense" || debugtext =="Penetrated Broken Comments Intense"
		ChangeHentaiExpression("intensepenetrationcomments")
	elseif debugtext == "Amused" || debugtext == "Penetrating Comments" || debugtext == "Foreplay Tease Orgasm" ||  debugtext == "Male Orgasmed Inside Femdom"
		ChangeHentaiExpression("Amused")
	elseif debugtext == "Ending Orgasmed Inside Pussy" || debugtext == "Ending Orgasmed Inside Mouth" || debugtext == "After Orgasm Comments" || debugtext == "Ending Orgasmed Inside Ass"
		ChangeHentaiExpression("Ending")
	elseif debugtext == "PenetrativeCommentsIntense" || debugtext == "AskForPacingBreak" || debugtext == "TeaseAggressivePartner" || debugtext == "IntenseAnal" || debugtext == "Intense Transition Comments"
		ChangeHentaiExpression("intensepenetrationcomments")
	elseif debugtext == "Foreplay Handjob Comments" || debugtext == "Foreplay Footjob Comments" || debugtext == "Foreplay BoobJob Comments" || debugtext == "GreetLoadedFamiliar" || debugtext == "GreetFamiliar" || debugtext == "GreetLover"
		ChangeHentaiExpression("Greeting")
	elseif debugtext == "CameInAss" || debugtext == "CameInPussy" || debugtext == "CameInMouth"
		ChangeHentaiExpression("penetrationcomments")
	elseif debugtext == "PenetrativeCommentssoft" || debugtext == "Male Orgasmed Inside Mouth" || debugtext == "Stimulated Comments"
		ChangeHentaiExpression("penetrationcomments")
	elseif  debugtext == "Stimulated Victim Comments" || debugtext == "Penetrated Comments VIctim" || debugtext == "Male Orgasmed Inside Victim" || debugtext == "Unamused" || (debugtext == "NoticeMaleWantsMore" && femaleisvictim())
		ChangeHentaiExpression("unamused")
	elseif debugtext == "UnamusedEnd" || debugtext == "Ending Victim Comments"
		ChangeHentaiExpression("unamusedending")
	elseif debugtext == "Male Orgasmed Outside" || debugtext == "Male Orgasmed Inside" || debugtext == "ReadyToGetGoing" || debugtext == "Ready To Get Going" || debugtext == "InAwe" || (debugtext == "NoticeMaleWantsMore" && !femaleisvictim())
		ChangeHentaiExpression("inawe")
	elseif debugtext == "Penetrated Grunt Over The Top" || debugtext == "Penetrated Double Comments" || debugtext == "Penetrated Comments Victim Intense" || debugtext == "SensitivePleasure" || debugtext == "AfterOrgasmArouse" || debugtext =="Insertion Over The Top" || debugtext =="Orgasm Over The Top" || debugtext =="Penetrated Comments Over The Top"
		ChangeHentaiExpression("overthetop")
	elseif debugtext == "OnTheAttack" || debugtext == "Foreplay Femdom Comments" || debugtext == "Penetrated Comments Femdom" || debugtext == "Penetrated Comments Femdom Intense"
		ChangeHentaiExpression("attackingcomments")
	elseif debugtext == "PullOut" || debugtext == "Penetrated Tell Male to Pull Out"
		ChangeHentaiExpression("pullout")
	elseif debugtext == "TeaseMaleCloseToOrgasmSoft" || debugtext == "MaleCloseNotice" || debugtext == "MaleCloseAlready" || debugtext == "CumTogetherTease" || debugtext == "Male Orgasm Soon Ask For Anal Cum" || debugtext == "Male Orgasm Soon Ask For Vaginal Cum"
		ChangeHentaiExpression("maleclosetoorgasm")
	elseif debugtext == "TeaseMaleCloseToOrgasmIntense" || debugtext == "Male Orgasm Soon Ask for Anal Cum Intense" || debugtext == "Male Orgasm Soon Ask For Vaginal Cum Intense"
		ChangeHentaiExpression("maleclosetoorgasmintense")
	elseIf debugtext == "MyTurnToCum" || debugtext == "Orgasm Soon Comments"
		ChangeHentaiExpression("closetoorgasm")
	elseif debugtext == "NearOrgasmExclamations" || debugtext =="Orgasm Soon Comments Intense"
		ChangeHentaiExpression("closetoorgasmintense")
	elseif (debugtext == "AfterOrgasmRemarks" && ASLcurrentlyintense) || debugtext == "After Orgasm Comments Intense" || debugtext == "Male Orgasmed Inside Intense"
		ChangeHentaiExpression("intenseafterorgasmcomments")
	elseif debugtext == "AfterOrgasmRemarks" || debugtext == "Satisfied"
		ChangeHentaiExpression("afterorgasmcomments")
	elseif IsFemdom()
		ChangeHentaiExpression("attacking")
	elseif debugtext == "PenetrativeGrunts" || debugtext == "Penetrated Grunt" || debugtext == "Penetrated Grunt Victim"
		ChangeHentaiExpression("grunt")
	elseif debugtext == "NearOrgasmNoises" || debugtext == "Penetrated Grunt Intense" || debugtext == "Penetrated Grunt Victim Intense"
		ChangeHentaiExpression("intensegrunt")
	elseif debugtext == "AfterOrgasmExclamations" || debugtext == "Breathing Intense" || debugtext == "Panting" || debugtext == "Panting Heavy"
		ChangeHentaiExpression("Panting")
	elseif IsGettingStimulated() && ASLCurrentlyintense
		ChangeHentaiExpression("grunt")
	elseif IsGettingStimulated() || debugtext == "BreathySoft" || debugtext == "Foreplaysoft" || debugtext == "Breathing"
		ChangeHentaiExpression("LeadIn")
	else
		if !IsSuckingoffOther() && debugtext != "PullOutGape"
			printdebug(" SLOVE " + debugtext + " Has No Expressions conditions ")
		endif
		ChangeHentaiExpression("")
	endif

Endfunction

Bool Function IsfinalStage()
	return currentstage == MasterScript.GetStagesCount()
endfunction



;SLO VE: GetLegacyStageNum/GetLegacyStagesCount moved behind the Director
;(GetStageNum/GetStagesCount) in the variant unification - they were the last
;SexlabRegistry reference keeping this script P+-bound.
