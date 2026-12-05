package states;

import flixel.FlxG;
import flixel.FlxObject;
import flixel.util.FlxDirectionFlags;
import flixel.util.FlxSave;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.group.FlxGroup;
import flixel.group.FlxGroup.FlxTypedGroup;

import data.objects.Player;
import states.menus.CharacterState;

import data.backend.StageData;
import data.backend.StageData.LevelBin;

import states.online.MultiPlayer;
import states.online.MultiPlayer.RemotePlayer;

import substates.PauseSubState;

#if mobile
import mobile.data.MobileInputManager;
#end

#if DISCORD_ALLOWED
import data.debug.DiscordRPC;
#end

#if ELLAWY_ALLOWED
import data.scripts.GameEllawyScript;
#end

class RemotePlayerGhost extends Player
{
	public var netId:String;
	public var nameTag:FlxText;

	public function new(netId:String, name:String)
	{
		super(0, 0, 'Ellawy', false);
		this.netId = netId;

		nameTag = new FlxText(0, 0, 120, name, 12);
		nameTag.setFormat(null, 12, FlxColor.CYAN, CENTER, OUTLINE, FlxColor.BLACK);
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);

		if (nameTag != null)
		{
			nameTag.setPosition(x + (width / 2) - (nameTag.width / 2), y - 20);
		}
	}
}

class PlayState extends GameState
{
	public var player:Player;
	public var partner:Player;
	public var variables:Map<String, Dynamic> = new Map<String, Dynamic>();
	public static var curStage:String = 'ATown';
	public static var saveSlot:Int = 0;
	public static var noSave:Bool = true;

	/** Set by the level editor's PLAY button; act clear / BACKSPACE then return to the editor. */
	public static var fromEditor:Bool = false;
	/** Every level has this many acts: act 1 -> act 2 -> next level's act 1. */
	public static inline var MAX_ACTS:Int = 2;
	private static var carryPending:Bool = false;
	private static var carryScore:Int = 0;
	private static var carryLives:Int = 3;

	private var elapsedTime:Float = 0;
	private var rpcTimer:Float = 0;
	private var netUpdateTimer:Float = 0;

	private static inline var NET_UPDATE_INTERVAL:Float = 0.05;
	private static inline var CHAT_LOG_MAX:Int = 6;
	private static inline var CHAT_LOG_DURATION:Float = 6;

	public static var isOnlineMode:Bool = false;
	private var remoteGhosts:Map<String, RemotePlayerGhost> = new Map();
	private var ghostGroup:FlxTypedGroup<RemotePlayerGhost>;
	private var nameTagGroup:FlxTypedGroup<FlxText>;
	private var chatOverlay:FlxText;
	private var chatLog:Array<String> = [];
	private var chatInputActive:Bool =false;
	private var chatBuffer:String = "";

	private var paused:Bool = false;
	private var testGround:FlxSprite;
	private var groundSegments:FlxTypedGroup<FlxSprite>;
	private var grassTop:FlxSprite;
	private var backgroundLayers:FlxTypedGroup<FlxSprite>;
	private var flashGroup:FlxTypedGroup<FlxSprite>;
	private var levelData:LevelBin;
	private var flashCount:Int = 0;
	private var scoreValue:Int = 0;
	public var lives:Int = 3;
	private var livesHud:FlxText;
	private var stageCompletionStarted:Bool = false;
	private var worldWidth:Float = 1920;

	private var goalSprite:FlxSprite;
	private var clearGroup:FlxTypedGroup<FlxText>;
	private var clearTimer:Float = 0;
	private var clearShown:Bool = false;
	private var clearProceeded:Bool = false;
	private var clearTotal:Int = 0;
	private var titleCard:FlxText;
	private var titleCardTimer:Float = 0;

	public var timer:FlxText;
	public var score:FlxText;
	public var flash:FlxText;
	private var boostBarBack:FlxSprite;
	private var boostBarFill:FlxSprite;
	private var boostLabel:FlxText;

	#if mobile
	public var manager:MobileInputManager;
	#end

	#if ELLAWY_ALLOWED
	public var ellawyScripts:Array<GameEllawyScript> = [];
	#end

	public var debugGroup:FlxTypedGroup<FlxText>;
	public static var instance:PlayState;

	public function new():Void
	{
		super();
		instance = this;

		#if mobile
		manager = new MobileInputManager();
		#end
	}

	override public function create():Void
	{
		super.create();

		// Score and lives carry over between acts / levels.
		if (carryPending)
		{
			scoreValue = carryScore;
			lives = carryLives;
			carryPending = false;
		}

		debugGroup = new FlxTypedGroup<FlxText>();
		add(debugGroup);

		#if ELLAWY_ALLOWED
		for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'scripts/'))
        {
            for (file in Paths.readDirectory(folder))
            {
                if (file.toLowerCase().endsWith('.ellawy'))
                {
                    initEllawyScript(folder + file);
                }
            }
        }
		#end

		levelData = LevelBin.load(curStage);

		// Load the selected level from .ellawy; .bin is only a legacy fallback.
		FlxG.camera.bgColor = FlxColor.BLACK;
		backgroundLayers = new FlxTypedGroup<FlxSprite>();
		add(backgroundLayers);

		if (levelData == null) {
			trace("[PlayState] Missing level file: levels/" + curStage + "/" + curStage + ".ellawy (or legacy .bin). Returning to menu.");
			GameState.switchState(new MenuState());
			return;
		}

		// Load external image files referenced by the selected Ellawy level.
		var packedFloor = StageData.addLevelImages(curStage, backgroundLayers, levelData);
		worldWidth = levelData.worldWidth > 0 ? levelData.worldWidth : 1920;

		var groundY:Float = packedFloor != null ? packedFloor.y : levelData.groundY;
		groundSegments = new FlxTypedGroup<FlxSprite>();
		add(groundSegments);

		var hasPlatforms:Bool = levelData.platforms != null && levelData.platforms.length > 0;

		if (packedFloor != null) {
			packedFloor.immovable = true;
			packedFloor.allowCollisions = FlxDirectionFlags.UP; 
			
			groundSegments.add(packedFloor);
			testGround = packedFloor;
			worldWidth = Math.max(worldWidth, packedFloor.width);
		} else if (!hasPlatforms) {
			// No ground layer and no platforms: keep a safety floor so the player can never fall forever.
			var floor = new FlxSprite(0, groundY);
			floor.makeGraphic(Std.int(worldWidth), 24, FlxColor.TRANSPARENT);
			floor.immovable = true;
			floor.allowCollisions = FlxDirectionFlags.UP;
			groundSegments.add(floor);
			testGround = floor;
		}

		// One-way platform blocks placed by the level editor (solid from above only).
		if (hasPlatforms)
		{
			for (block in levelData.platforms)
			{
				var bw:Int = Std.int(Math.max(1, block.w));
				var bh:Int = Std.int(Math.max(1, block.h));
				var solid = new FlxSprite(block.x, block.y);
				solid.makeGraphic(bw, bh, 0xFF2F6B3A);
				solid.immovable = true;
				solid.allowCollisions = FlxDirectionFlags.UP;
				groundSegments.add(solid);

				var lip = new FlxSprite(block.x, block.y);
				lip.makeGraphic(bw, Std.int(Math.min(6, bh)), 0xFF5BBF6A);
				add(lip); // visual only, not part of the collision group
			}
		}

		// Goal post that ends the act.
		if (levelData.goalX >= 0)
		{
			var goalTop:Float = levelData.goalY >= 0 ? levelData.goalY : groundY - LevelBin.GOAL_H;
			goalSprite = new FlxSprite(levelData.goalX, goalTop);
			goalSprite.makeGraphic(LevelBin.GOAL_W, LevelBin.GOAL_H, 0xFFE04040);
			add(goalSprite);
		}

		var characterName:String = CharacterState.selectedCharacter;
		if (characterName == null || characterName.length == 0)
		{
			characterName = Player.DEFAULT_CHARACTER;
		}

		var mainChar:String = characterName;
		var partnerChar:String = "";

		if (characterName == "Ellawy+") {
			mainChar = "Ellawy";
			partnerChar = "Hamedo";
		}

		var spawnX:Float = levelData != null ? levelData.playerX : 500;
		var hasCustomSpawn:Bool = levelData != null && levelData.playerY >= 0;
		var spawnY:Float = hasCustomSpawn ? levelData.playerY : groundY;
		player = new Player(spawnX, spawnY, mainChar, false);
		//player.updateHitbox();
		if (!hasCustomSpawn) player.y = groundY - player.height;
		player.velocity.set(0, 0);
		player.grounded = !hasCustomSpawn;
		if (!hasCustomSpawn) player.touching = FlxDirectionFlags.FLOOR;
		add(player);

		if (partnerChar != "") {
			partner = new Player(450, 130, partnerChar, true);
			partner.followTarget = player;
			//partner.updateHitbox();
			partner.y = groundY - partner.height;
			partner.velocity.set(0, 0);
			partner.grounded = true;
			partner.touching = FlxDirectionFlags.FLOOR;
			
			partner.moveSpeed *= 0.80;
			partner.maxMoveSpeed *= 0.80;
			partner.maxVelocity.x = partner.maxMoveSpeed;
			
			add(partner);
		}

		FlxG.camera.follow(player, LOCKON, 0.05);
		FlxG.camera.setScrollBounds(0, worldWidth, 0, FlxG.height);
		FlxG.camera.zoom = levelData.cameraZoom / 1000;

		var deadzoneWidth = levelData.cameraDeadzoneWidth > 0 ? levelData.cameraDeadzoneWidth : 200;
		var deadzoneHeight = levelData.cameraDeadzoneHeight > 0 ? levelData.cameraDeadzoneHeight : 200;
		FlxG.camera.deadzone = new flixel.math.FlxRect(
			(FlxG.width / 2) - (deadzoneWidth / 2),
			(FlxG.height / 2) - (deadzoneHeight / 2),
			deadzoneWidth,
			deadzoneHeight
		);

		var hudX:Float = 16;
		var hudY:Float = 12;
		var hudLineHeight:Float = 19;

		score = new FlxText(hudX, hudY, 150, "SCORE:  0", 16);
		score.setFormat(null, 16, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
		score.scrollFactor.set(0, 0);
		score.cameras = [FlxG.camera];
		debugGroup.add(score);

		timer = new FlxText(hudX, hudY + hudLineHeight, 150, "TIME:  0'00''00", 16);
		timer.setFormat(null, 16, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
		timer.scrollFactor.set(0, 0);
		timer.cameras = [FlxG.camera];
		debugGroup.add(timer);

		flash = new FlxText(hudX, hudY + hudLineHeight * 2, 150, "FLASH:  0", 16);
		flash.setFormat(null, 16, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
		flash.scrollFactor.set(0, 0);
		flash.cameras = [FlxG.camera];
		debugGroup.add(flash);

		livesHud = new FlxText(16, FlxG.height - 28, 150, "Ali.A x 3", 14);
		livesHud.setFormat(null, 14, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
		livesHud.scrollFactor.set(0, 0);
		livesHud.cameras = [FlxG.camera];
		debugGroup.add(livesHud);

		var boostX:Float = FlxG.width - 154;
		boostBarBack = new FlxSprite(boostX, 25);
		boostBarBack.makeGraphic(138, 14, 0xFF101820);
		boostBarBack.scrollFactor.set(0, 0);
		boostBarBack.cameras = [FlxG.camera];
		add(boostBarBack);

		boostBarFill = new FlxSprite(boostX + 2, 27);
		boostBarFill.makeGraphic(134, 10, 0xFFFFD52A);
		boostBarFill.scrollFactor.set(0, 0);
		boostBarFill.cameras = [FlxG.camera];
		add(boostBarFill);

		boostLabel = new FlxText(boostX, 5, 138, "BOOST", 12);
		boostLabel.setFormat(null, 12, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
		boostLabel.scrollFactor.set(0, 0);
		boostLabel.cameras = [FlxG.camera];
		debugGroup.add(boostLabel);
		updateBoostHud();

		// "<STAGE> ZONE / ACT n" title card, fades out after a moment.
		titleCard = new FlxText(0, FlxG.height * 0.35, FlxG.width, curStage.toUpperCase() + " ZONE\nACT " + StageData.currentAct, 36);
		titleCard.setFormat(null, 36, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
		titleCard.scrollFactor.set(0, 0);
		titleCard.cameras = [FlxG.camera];
		add(titleCard);

		if (fromEditor)
		{
			var hint = new FlxText(0, FlxG.height - 24, FlxG.width, "TEST MODE  -  BACKSPACE: back to editor", 12);
			hint.setFormat(null, 12, FlxColor.LIME, CENTER, OUTLINE, FlxColor.BLACK);
			hint.scrollFactor.set(0, 0);
			hint.cameras = [FlxG.camera];
			add(hint);
		}

		flashGroup = new FlxTypedGroup<FlxSprite>();
		add(flashGroup);
		if (levelData != null) levelData.addFlashes(flashGroup);
		flashCount = 0;
		updateFlashHud();

		if (levelData != null && levelData.music != null && levelData.music.length > 0)
			FlxG.sound.playMusic(Paths.music(levelData.music), 1, true);
		else
			FlxG.sound.music.resume();

		#if mobile
		addCustomDPad('EXITE', 'PLAY');
		addCustomDPadCam();
		#end

		#if DISCORD_ALLOWED
		DiscordClient.changePresence('Play - Ali Alafandy Game', null);
		#end

		isOnlineMode = (MultiPlayer.instance != null && MultiPlayer.instance.isConnected());
		if (isOnlineMode) setupOnlineMode();

		#if ELLAWY_ALLOWED
		trace('Current mod directory: ${Mods.currentModDirectory}');
		trace('Global mods: ${Mods.getGlobalMods()}');
		trace('All mod directories: ${Mods.getModDirectories()}');

		for (script in ellawyScripts) {
			if (script != null) script.set("isPartner", false);
		}

		var scriptResult:Dynamic = callOnEllawyScripts('onLoadGame', []);
		if (scriptResult == null)
			scriptResult = callOnEllawyScripts('onCreate', []);

		if (scriptResult != null && Reflect.hasField(scriptResult, "charLoad"))
		{
			var charPath:String = Std.string(Reflect.field(scriptResult, "charLoad"));
			var charName:String = charPath.split("/").pop();
			if (charName != null && charName.length > 0)
			{
				remove(player, true);
				player.destroy();
				player = new Player(500, 130, charName, false);
				player.updateHitbox();
				player.y = groundY - player.height;
				player.velocity.set(0, 0);
				player.grounded = true;
				player.touching = FlxDirectionFlags.FLOOR;
				add(player);
				FlxG.camera.follow(player, LOCKON, 0.05);
				addTextToDebug("Ellawy selected character: " + charName, FlxColor.GREEN);
			}
		}

		if (partner != null) {
			for (script in ellawyScripts) {
				if (script != null) script.set("isPartner", true);
			}

			var partnerResult:Dynamic = callOnEllawyScripts('onLoadGame', []);
			if (partnerResult != null && Reflect.hasField(partnerResult, "partnerLoad"))
			{
				var partnerPath:String = Std.string(Reflect.field(partnerResult, "partnerLoad"));
				var partnerName:String = partnerPath.split("/").pop();
				if (partnerName != null && partnerName.length > 0)
				{
					remove(partner, true);
					partner.destroy();
					partner = new Player(450, 130, partnerName, true);
					partner.followTarget = player;
					//partner.updateHitbox();
					partner.y = groundY - partner.height;
					partner.velocity.set(0, 0);
					partner.grounded = true;
					partner.touching = FlxDirectionFlags.FLOOR;
					partner.moveSpeed *= 0.80;
					partner.maxMoveSpeed *= 0.80;
					partner.maxVelocity.x = partner.maxMoveSpeed;
					add(partner);
					addTextToDebug("Ellawy selected partner: " + partnerName, FlxColor.GREEN);
				}
			}
		}

		for (script in ellawyScripts) {
			if (script != null) script.set("isPartner", false);
		}
		#end
	}

	// ------------------------------------------------------------------
	// Act flow: act 1 -> act 2 -> next level's act 1 (Sonic style)
	// ------------------------------------------------------------------

	private function beginActClear():Void
	{
		if (stageCompletionStarted) return;
		stageCompletionStarted = true;
		clearTimer = 0;
	}

	private function updateActClear(elapsed:Float):Void
	{
		clearTimer += elapsed;
		if (goalSprite != null && !clearShown)
			goalSprite.scale.x = Math.max(0.08, Math.abs(Math.cos(clearTimer * 9)));
		if (!clearShown && clearTimer >= 1.2) showActClear();
		if (clearTimer >= 5.0) proceedAfterAct();
	}

	private function getTimeBonus(seconds:Int):Int
	{
		if (seconds < 30) return 50000;
		if (seconds < 45) return 10000;
		if (seconds < 60) return 5000;
		if (seconds < 90) return 4000;
		if (seconds < 120) return 3000;
		if (seconds < 180) return 2000;
		if (seconds < 240) return 1000;
		if (seconds < 300) return 500;
		return 0;
	}

	private function showActClear():Void
	{
		clearShown = true;
		if (goalSprite != null)
		{
			goalSprite.scale.x = 1;
			goalSprite.color = 0xFF40C060;
		}

		var timeBonus:Int = getTimeBonus(Std.int(elapsedTime));
		var ringBonus:Int = flashCount * 100;
		clearTotal = timeBonus + ringBonus;
		scoreValue += clearTotal;

		var lines:Array<String> = [
			curStage.toUpperCase() + " ZONE",
			"ACT " + StageData.currentAct + " CLEAR",
			"TIME BONUS    " + timeBonus,
			"RING BONUS    " + ringBonus,
			"TOTAL         " + clearTotal
		];

		clearGroup = new FlxTypedGroup<FlxText>();
		add(clearGroup);
		var lineY:Float = FlxG.height * 0.28;
		for (i in 0...lines.length)
		{
			var big:Bool = i < 2;
			var size:Int = big ? 32 : 20;
			var text = new FlxText(0, lineY, FlxG.width, lines[i], size);
			text.setFormat(null, size, i == 1 ? FlxColor.YELLOW : FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
			text.scrollFactor.set(0, 0);
			text.cameras = [FlxG.camera];
			clearGroup.add(text);
			lineY += big ? 46 : 32;
		}
	}

	private function returnToEditor():Void
	{
		fromEditor = false;
		GameState.switchState(new states.editors.LevelEditorState(curStage, StageData.currentAct));
	}

	private function proceedAfterAct():Void
	{
		if (clearProceeded) return;
		clearProceeded = true;

		if (fromEditor)
		{
			returnToEditor();
			return;
		}

		carryScore = scoreValue;
		carryLives = lives;
		carryPending = true;

		if (StageData.currentAct < MAX_ACTS)
		{
			StageData.currentAct += 1;
			StageData.loadDirectory(curStage, StageData.currentAct);
			FlxG.switchState(new PlayState());
			return;
		}

		var nextName = levelData != null ? levelData.nextStage : "";
		if (nextName == null || nextName.length == 0) nextName = StageData.getNextStageName(curStage);
		if (nextName != null && nextName.length > 0)
		{
			curStage = nextName;
			StageData.currentAct = 1;
			StageData.loadDirectory(curStage, 1);
			FlxG.switchState(new PlayState());
		}
		else
		{
			// Last level: back to the menu instead of soft-locking.
			carryPending = false;
			StageData.currentAct = 1;
			GameState.switchState(new MenuState());
		}
	}

	private function snapToGround(char:Player):Void
	{
		if (char == null || groundSegments == null) return;
		for (floor in groundSegments.members)
		{
			if (floor != null && floor.exists) char.snapToFloorTop(floor);
		}
	}

	private function collectFlash(playerSprite:FlxObject, flashSprite:FlxObject):Void
	{
		var item:FlxSprite = cast flashSprite;
		if (item == null || !item.exists) return;
		var collected:Int = item.ID > 0 ? item.ID : 1;
		flashCount += collected;
		scoreValue += collected * 100;
		item.kill();
		updateFlashHud();
		updateScoreHud();
	}

	private function updateFlashHud():Void
	{
		if (flash != null) flash.text = 'RINGS  $flashCount';
	}

	private function updateScoreHud():Void
	{
		if (score != null) score.text = 'SCORE  $scoreValue';
	}

	private function updateTimeHud():Void
	{
		if (timer == null) return;
		var totalCentiseconds:Int = Std.int(elapsedTime * 100);
		var minutes:Int = Std.int(totalCentiseconds / 6000);
		var seconds:Int = Std.int((totalCentiseconds % 6000) / 100);
		var centiseconds:Int = totalCentiseconds % 100;
		var secText:String = seconds < 10 ? '0$seconds' : Std.string(seconds);
		var centiText:String = centiseconds < 10 ? '0$centiseconds' : Std.string(centiseconds);
		timer.text = 'TIME  $minutes\'$secText"$centiText';
	}

	private function updateLivesHud():Void
	{
		if (livesHud != null) livesHud.text = 'LIVES  x $lives';
	}

	private function updateBoostHud():Void
	{
		if (player == null || boostBarFill == null) return;
		var amount:Float = Math.max(0, Math.min(1, player.boostEnergy / player.maxBoostEnergy));
		boostBarFill.scale.x = amount;
		boostBarFill.alpha = amount > 0.25 ? 1 : 0.65;
		if (boostLabel != null)
			boostLabel.text = player.isBoosting ? "BOOST!" : "BOOST";
	}
	private function setupOnlineMode():Void
	{
		ghostGroup = new FlxTypedGroup<RemotePlayerGhost>();
		nameTagGroup = new FlxTypedGroup<FlxText>();

		add(ghostGroup);
		add(nameTagGroup);

		chatOverlay = new FlxText(10, 70, FlxG.width - 20, "", 14);
		chatOverlay.setFormat(null, 14, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
		chatOverlay.scrollFactor.set(0, 0);
		add(chatOverlay);

		for (remote in MultiPlayer.instance.getPlayers())
		{
			spawnGhost(remote);
		}

		MultiPlayer.instance.on("player_joined", onRemotePlayerJoined);
		MultiPlayer.instance.on("player_left", onRemotePlayerLeft);
		MultiPlayer.instance.on("chat", onRemoteChat);
		MultiPlayer.instance.on("connection_lost", onConnectionLost);

		#if (js || sys)
		openfl.Lib.current.stage.addEventListener(openfl.events.TextEvent.TEXT_INPUT, onChatTextInput);
		#end
	}

	private function spawnGhost(remote:RemotePlayer):Void
	{
		if (remoteGhosts.exists(remote.id))
		{
			return;
		}

		var ghost = new RemotePlayerGhost(remote.id, remote.name);
		ghost.x = remote.x;
		ghost.y = remote.y;
		remoteGhosts.set(remote.id, ghost);
		ghostGroup.add(ghost);
		nameTagGroup.add(ghost.nameTag);
	}

	private function removeGhost(netId:String):Void
	{
		if (!remoteGhosts.exists(netId))
		{
			return;
		}

		var ghost = remoteGhosts.get(netId);
		ghostGroup.remove(ghost, true);
		nameTagGroup.remove(ghost.nameTag, true);
		remoteGhosts.remove(netId);
		ghost.destroy();
	}

	private function onRemotePlayerJoined(remote:RemotePlayer):Void
	{
		spawnGhost(remote);
		pushChatLog('* ${remote.name} joined');
	}

	private function onRemotePlayerLeft(remote:RemotePlayer):Void
	{
		removeGhost(remote.id);
		pushChatLog('* ${remote.name} left');
	}

	private function onRemoteChat(data:Dynamic):Void
	{
		pushChatLog('${data.name}: ${data.message}');
	}

	private function onConnectionLost(_:Dynamic):Void
	{
		pushChatLog('* Connection lost, reconnecting...');
	}

	private function pushChatLog(line:String):Void
	{
		chatLog.push(line);

		if (chatLog.length > CHAT_LOG_MAX)
		{
			chatLog.shift();
		}

		if (chatOverlay != null)
		{
			chatOverlay.text = chatLog.join("\n");
		}
	}

	override public function update(elapsed:Float):Void
	{
		// create() can redirect to the menu when a level is missing or invalid.
		// Do not run gameplay update on a partially initialized state.
		if (player == null) return;

		if (!paused) elapsedTime += elapsed;
		rpcTimer += elapsed;
		updateTimeHud();
		updateScoreHud();
		updateLivesHud();

		// Clamp before input/physics so the player cannot gain momentum outside the level.
		clampPlayerToWorld();

		if (!paused && player != null)
		{
			handleInput();
			if (partner != null) partner.updatePartnerAI(elapsed);
		}

		super.update(elapsed);

		// Clamp again after physics to prevent tunnelling through the level edges.
		clampPlayerToWorld();
		updateBoostHud();

		if (!paused && player != null && groundSegments != null)
		{
			FlxG.collide(player, groundSegments);
			snapToGround(player);
			player.updateGroundState();

			if (partner != null)
			{
				FlxG.collide(partner, groundSegments);
				snapToGround(partner);
				partner.updateGroundState();
			}
		}

		if (!paused && player != null && flashGroup != null)
			FlxG.overlap(player, flashGroup, collectFlash);

		// Reaching the goal post (or the level edge if there is none) clears the act.
		if (!paused && player != null && !stageCompletionStarted)
		{
			var reachedGoal:Bool = goalSprite != null
				? (player.x + player.width * 0.5 >= goalSprite.x)
				: (player.x >= (worldWidth - player.width - 8));
			if (reachedGoal) beginActClear();
		}
		if (!paused && stageCompletionStarted) updateActClear(elapsed);

		if (titleCard != null)
		{
			titleCardTimer += elapsed;
			if (titleCardTimer > 1.6) titleCard.alpha = Math.max(0, 1 - (titleCardTimer - 1.6) / 0.6);
			if (titleCard.alpha <= 0)
			{
				remove(titleCard, true);
				titleCard.destroy();
				titleCard = null;
			}
		}

		if (fromEditor && !paused && FlxG.keys.justPressed.BACKSPACE)
		{
			returnToEditor();
			return;
		}

		#if DISCORD_ALLOWED
		if (rpcTimer >= 1)
		{
			rpcTimer = 0;
			DiscordClient.changePresence('Playing Ali-A Game\n' + 'Play - ' + 'Time: ' + Std.int(elapsedTime), null);
		}
		#end

		if (isOnlineMode)
		{
			updateOnlineMode(elapsed);
		}

		#if ELLAWY_ALLOWED
		callOnEllawyScripts('onUpdate', [elapsed]);
		#end

		if (!paused && (FlxG.keys.justPressed.ESCAPE || FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.P
				#if mobile
				#if android || FlxG.android.justReleased.BACK || customDPad.pauseButton.justPressed
				#else || customDPad.pauseButton.justPressed #end
				#end
			))
		{
			FlxG.sound.play(Paths.sound('cancel_sound'));
			openPauseMenu();
			return;
		}

		/*
		if (FlxG.keys.justPressed.E #if mobile || customDPad.powerButton.justPressed #end)
		{
				GameState.switchState(new TestState());
		}
		*/
	}

	private function clampPlayerToWorld():Void
	{
		if (player == null) return;
		var rightLimit:Float = Math.max(0, worldWidth - player.width);
		if (player.x < 0)
		{
			player.x = 0;
			if (player.velocity.x < 0) player.velocity.x = 0;
		}
		else if (player.x > rightLimit)
		{
			player.x = rightLimit;
			if (player.velocity.x > 0) player.velocity.x = 0;
		}
	}

	private function handleInput():Void
	{
		if (chatInputActive || paused || player == null)
		{
			return;
		}

		var leftPressed:Bool = FlxG.keys.pressed.LEFT || FlxG.keys.pressed.A;
		var rightPressed:Bool = FlxG.keys.pressed.RIGHT || FlxG.keys.pressed.D;
		
		var jumpPressed:Bool = FlxG.keys.justPressed.SPACE || FlxG.keys.justPressed.Z;
		var jumpHeld:Bool = FlxG.keys.pressed.SPACE || FlxG.keys.pressed.Z;
		var powerPressed:Bool = FlxG.keys.pressed.X || FlxG.keys.pressed.SHIFT;
		
		var upPressed:Bool = FlxG.keys.pressed.UP || FlxG.keys.pressed.W;
		var downPressed:Bool = FlxG.keys.pressed.DOWN || FlxG.keys.pressed.S;

		#if mobile
		if (customDPad != null)
		{
			leftPressed = leftPressed || customDPad.buttonLeft.justPressed || customDPad.buttonLeft.pressed;
			rightPressed = rightPressed || customDPad.buttonRight.justPressed || customDPad.buttonRight.pressed;
			upPressed = upPressed || customDPad.buttonUp.justPressed || customDPad.buttonUp.pressed;
			downPressed = downPressed || customDPad.buttonDown.justPressed || customDPad.buttonDown.pressed;
			// Sonic needs a fresh press (spin dash revs, jump), so only justPressed counts as a press.
			jumpPressed = jumpPressed || customDPad.jumpButton.justPressed;
			jumpHeld = jumpHeld || customDPad.jumpButton.pressed;
			powerPressed = powerPressed || customDPad.powerButton.justPressed || customDPad.powerButton.pressed;
		}
		#end

		// After touching the goal post: walk off, then stand still while the results show.
		if (stageCompletionStarted)
		{
			player.moveCharacter(clearShown ? 0 : 1, false, false, false, false, false);
			return;
		}

		var direction:Float = 0;

		if (leftPressed)
		{
			direction -= 1;
		}

		if (rightPressed)
		{
			direction += 1;
		}

		if (upPressed && Math.abs(player.velocity.x) <= 10 && (player.grounded || player.isTouching(FlxDirectionFlags.FLOOR) || player.velocity.y == 0))
		{
			FlxG.camera.followLerp = 0.05;
			FlxG.camera.focusOn(new flixel.math.FlxPoint(player.getMidpoint().x, player.getMidpoint().y - 80));
		}
		else if (downPressed && Math.abs(player.velocity.x) <= 10 && (player.grounded || player.isTouching(FlxDirectionFlags.FLOOR) || player.velocity.y == 0))
		{
			FlxG.camera.followLerp = 0.05;
			FlxG.camera.focusOn(new flixel.math.FlxPoint(player.getMidpoint().x, player.getMidpoint().y + 80));
		}
		else
		{
			FlxG.camera.follow(player, LOCKON, 0.05);
		}

		player.moveCharacter(direction, jumpPressed, upPressed, downPressed, powerPressed, jumpHeld);
	}

	private function updateOnlineMode(elapsed:Float):Void
	{
		if (MultiPlayer.instance == null)
		{
			return;
		}

		MultiPlayer.instance.update(elapsed);
		netUpdateTimer += elapsed;

		if (netUpdateTimer >= NET_UPDATE_INTERVAL)
		{
			netUpdateTimer = 0;
			var animName:String = 'idle';

			if (player != null && player.animation.curAnim != null)
			{
				animName = player.animation.curAnim.name;
			}

			if (player != null)
			{
				MultiPlayer.instance.sendPlayerUpdate(player.x, player.y, animName);
			}
		}

		for (remote in MultiPlayer.instance.getPlayers())
		{
			var ghost = remoteGhosts.get(remote.id);
			if (ghost == null)
				continue;

			ghost.x = remote.x;
			ghost.y = remote.y;

			if (ghost.animation.curAnim == null || ghost.animation.curAnim.name != remote.animation)
			{
				if (ghost.animation.exists(remote.animation))
				{
					ghost.animation.play(remote.animation);
				}
			}
		}

		if (chatInputActive)
		{
			handleChatControlKeys();
		} else if (FlxG.keys.justPressed.T) {
			toggleChatInput(true);
		}
	}

	private function toggleChatInput(active:Bool):Void
	{
		chatInputActive = active;
		chatBuffer = "";
	}

	private function handleChatControlKeys():Void
	{
		if (FlxG.keys.justPressed.ENTER)
		{
			if (chatBuffer.length > 0)
			{
				MultiPlayer.instance.sendChat(chatBuffer);
				pushChatLog('${MultiPlayer.instance.localPlayerName}: $chatBuffer');
			}
			toggleChatInput(false);
		} else if (FlxG.keys.justPressed.ESCAPE) {
			toggleChatInput(false);
		} else if (FlxG.keys.justPressed.BACKSPACE && chatBuffer.length > 0) {
			chatBuffer = chatBuffer.substr(0, chatBuffer.length - 1);
		}
	}

	#if (js || sys)
	private function onChatTextInput(event:openfl.events.TextEvent):Void
	{
		if (!chatInputActive)
			return;

		if (event.text.charCodeAt(0) >= 32 && chatBuffer.length < 96)
		{
			chatBuffer += event.text;
		}
	}
	#end

	private function leaveOnlineMode():Void
	{
		if (!isOnlineMode)
			return;

		if (MultiPlayer.instance == null)
		{
			return;
		}

		MultiPlayer.instance.off("player_joined", onRemotePlayerJoined);
		MultiPlayer.instance.off("player_left", onRemotePlayerLeft);
		MultiPlayer.instance.off("chat", onRemoteChat);
		MultiPlayer.instance.off("connection_lost", onConnectionLost);

		#if (js || sys)
		openfl.Lib.current.stage.removeEventListener(openfl.events.TextEvent.TEXT_INPUT, onChatTextInput);
		#end
	}

	#if ELLAWY_ALLOWED
	public function initEllawyScript(file:String):Void
    {
        try
        {
            var sourceCode:String = null;
            
            #if sys
            if (sys.FileSystem.exists(file)) {
                sourceCode = sys.io.File.getContent(file);
            } else {
                sourceCode = Paths.getTextFromFile(file);
            }
            #else
            sourceCode = Paths.getTextFromFile(file);
            #end
            
            if (sourceCode == null) {
                addTextToDebug('ERROR: Could not read file ($file)', FlxColor.RED);
                return;
            }

            var script = new data.scripts.GameEllawyScript(file, sourceCode);
			
            script.set("PlayState", PlayState);
            script.set("FlxG", flixel.FlxG);
            script.set("Paths", Paths);
			script.set("Mods", Mods);
            
            script.set("print", Reflect.makeVarArgs(function(args:Array<Dynamic>) {
                addTextToDebug("[PRINT] " + args.map(Std.string).join(" "), FlxColor.GREEN);
            }));
            
            script.set("trace", Reflect.makeVarArgs(function(args:Array<Dynamic>) {
                addTextToDebug("[TRACE] " + args.map(Std.string).join(" "), FlxColor.GREEN);
            }));
            
            script.set("warn", Reflect.makeVarArgs(function(args:Array<Dynamic>) {
                addTextToDebug("[WARN] " + args.map(Std.string).join(" "), FlxColor.YELLOW);
            }));
            
            script.set("error", Reflect.makeVarArgs(function(args:Array<Dynamic>) {
                addTextToDebug("[ERROR] " + args.map(Std.string).join(" "), FlxColor.RED);
            }));
            
            ellawyScripts.push(script);
            script.call("onGame", []);
			script.call("onTest", []);
        }
        catch (e:Dynamic)
        {
            addTextToDebug('ERROR ON LOADING ($file): ${e}', FlxColor.RED);
        }
    }

	public function callOnEllawyScripts(funcToCall:String, args:Array<Dynamic> = null):Dynamic
	{
		var returnVal:Dynamic = null;
		if (args == null) args = [];

		for (script in ellawyScripts)
		{
			if (script != null)
			{
				var result = script.call(funcToCall, args);
				if (result != null) returnVal = result;
			}
		}
		return returnVal;
	}
	
	public function addTextToDebug(text:String, color:FlxColor):Void
	{
		if (debugGroup == null) return;

		var newText:flixel.text.FlxText = debugGroup.recycle(flixel.text.FlxText, function()
		{
			var txt = new flixel.text.FlxText(10, 0, 0, "", 12);
			txt.setFormat(null, 12, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
			txt.scrollFactor.set(0, 0);
			return txt;
		});

		newText.text = text;
		newText.color = color;
		newText.alpha = 1;
		newText.setPosition(10, 8);

		debugGroup.add(newText);

		debugGroup.forEachAlive(function(spr:flixel.text.FlxText)
		{
			if (spr != newText)
				spr.y += newText.height + 2;
		});

		flixel.util.FlxTimer.wait(6, function()
		{
			if (newText != null && newText.alive)
				newText.kill();
		});
	}
	#end

	public function openPauseMenu():Void
	{
		if (paused)
			return;

		paused = true;
		FlxG.sound.music.pause();
		openSubState(new PauseSubState());

		#if mobile
		removeCustomDPad();
		#end
	}

	override public function closeSubState():Void
	{
		paused = false;
		FlxG.sound.music.resume();
		super.closeSubState();

		#if mobile
		addCustomDPad('EXITE', 'PLAY');
		addCustomDPadCam();
		#end
	}

	override public function destroy():Void
	{
		leaveOnlineMode();

		if (remoteGhosts != null)
		{
			for (id in remoteGhosts.keys())
			{
				removeGhost(id);
			}
		}

		if (testGround != null)
		{
			testGround.kill();
			testGround.destroy();
			testGround = null;
		}

		#if ELLAWY_ALLOWED
		for (script in ellawyScripts) {
			if (script != null) {
				script.call("onDestroy", []);
			}
		}
		ellawyScripts = [];
		#end

		player = null;

		if (partner != null)
		{
			partner.destroy();
			partner = null;
		}

		super.destroy();
	}
}
