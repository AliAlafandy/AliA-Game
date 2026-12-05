package data.backend;

import bin.BIN;
import bin.BINValue;
import bin.BINObject;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.addons.display.FlxBackdrop;
import flixel.util.FlxAxes;
import flixel.util.FlxColor;
import flixel.group.FlxGroup.FlxTypedGroup;
import openfl.utils.Assets;
import data.scripts.GameEllawyScript;
import haxe.io.Bytes;

#if sys
import sys.FileSystem;
import sys.io.File;
#end
using StringTools;

/**
 * Stage and level asset access.
 *
 * Act 1: assets/levels/<LevelName>/<LevelName>.ellawy
 * Act N (N > 1): assets/levels/<LevelName>/<LevelName>_Act<N>.ellawy
 * A missing act file falls back to the Act 1 layout.
 * Legacy .bin level documents are read only when no .ellawy file exists.
 */
class StageData
{
	public static var forceNextDirectory:String = null;
	public static var currentAct:Int = 1;
	public static var groundSprite:FlxSprite = null;
	public static var floorCollider:FlxSprite = null;
	public static var hasPackedLevelAssets:Bool = false;
	public static var hasLoadedLevelImages:Bool = false;
	public static var loadedFromEllawy:Bool = false;

	/** Stage progression order; a level's nextStage can override this. */
	public static var stageOrder:Array<String> = ["ATown", "Neon", "Nature", "Wet", "Water", "Desert", "Mountain", "Fire", "Air", "Space", "Doom", "Flash", "Special", "Test"];

	public static function loadDirectory(stageName:String, act:Int = 1):Void
	{
		currentAct = act;
		var stageData:BINValue = getStageFile(stageName, act);

		if (stageData == null || !stageData.isObject())
		{
			forceNextDirectory = "";
			return;
		}

		var stageObject:BINObject = stageData.asObject();
		var directoryValue:BINValue = stageObject.get("directory");
		if (directoryValue != null)
		{
			var directory = directoryValue.asString("");
			if (directory != null && directory.length > 0)
			{
				forceNextDirectory = directory;
				return;
			}
		}

		forceNextDirectory = (stageName + act).toLowerCase();
	}

	public static function getLevelAssetPath(stageName:String, act:Int, fileName:String):String
	{
		var relative = "levels/" + stageName + "/" + fileName;
		#if MODS_ALLOWED
		var modPath = Paths.modFolders(relative);
		#if sys
		if (FileSystem.exists(modPath)) return modPath;
		#end
		#end
		return Paths.getSharedPath(relative);
	}

	public static function getNextStageName(stageName:String):String
	{
		var index = stageOrder.indexOf(stageName);
		if (index < 0 || index + 1 >= stageOrder.length) return "";
		return stageOrder[index + 1];
	}

	private static inline function field(data:Dynamic, name:String, fallback:Dynamic):Dynamic
	{
		if (data == null || !Reflect.hasField(data, name)) return fallback;
		var value = Reflect.field(data, name);
		return value == null ? fallback : value;
	}

	/** File name (without extension) of a level's act file. Act 1 keeps the plain level name. */
	public static function levelFileName(stage:String, act:Int):String
	{
		return act <= 1 ? stage : stage + "_Act" + act;
	}

	public static function ellawyFileExists(stage:String, fileName:String):Bool
	{
		var path = getLevelAssetPath(stage, currentAct, fileName + ".ellawy");
		#if sys
		if (FileSystem.exists(path)) return true;
		#end
		return Assets.exists(path);
	}

	/** The act file if it exists, otherwise the shared (Act 1) level file name. */
	public static function resolveLevelFileName(stage:String, act:Int):String
	{
		var file = levelFileName(stage, act);
		if (act > 1 && !ellawyFileExists(stage, file)) return stage;
		return file;
	}

	/** Every level folder found in assets/mods, ordered by stage progression. */
	public static function listLevels():Array<String>
	{
		var result:Array<String> = [];
		#if sys
		try
		{
			var dirs:Array<String> = [Paths.getSharedPath("levels")];
			#if MODS_ALLOWED
			dirs.push(Paths.modFolders("levels"));
			#end
			for (dir in dirs)
			{
				if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) continue;
				for (entry in FileSystem.readDirectory(dir))
					if (FileSystem.isDirectory(dir + "/" + entry) && result.indexOf(entry) < 0) result.push(entry);
			}
		}
		catch (e:Dynamic) {}
		#end
		if (result.length == 0) result = stageOrder.copy();
		result.sort(function(a:String, b:String):Int
		{
			var ia = stageOrder.indexOf(a);
			var ib = stageOrder.indexOf(b);
			if (ia < 0) ia = 9999;
			if (ib < 0) ib = 9999;
			if (ia != ib) return ia - ib;
			return a < b ? -1 : (a > b ? 1 : 0);
		});
		return result;
	}

	public static function hasEllawyLevelFile(stage:String):Bool
	{
		return ellawyFileExists(stage, resolveLevelFileName(stage, currentAct));
	}

	public static function loadEllawyLevel(stage:String):LevelBin
	{
		var fileName = resolveLevelFileName(stage, currentAct);
		var relative = "levels/" + stage + "/" + fileName + ".ellawy";
		var path = StageData.getLevelAssetPath(stage, StageData.currentAct, fileName + ".ellawy");
		var source:String = null;
		try
		{
			#if sys
			if (FileSystem.exists(path)) source = File.getContent(path);
			#end
			if (source == null && Assets.exists(path)) source = Assets.getText(path);
			if (source == null) return null;
			return parseEllawyLevel(stage, source);
		}
		catch (e:Dynamic) { trace("[StageData] Ellawy level error in " + relative + ": " + Std.string(e)); }
		return null;
	}

	public static function parseEllawyLevel(stage:String, source:String):LevelBin
	{
		try
		{
			var script = new GameEllawyScript("levels/" + stage + "/" + stage + ".ellawy", source);
			var raw:Dynamic = script.get("level");
			if (raw == null) raw = script.call("onLoadLevel");
			if (raw == null) throw "Define local level = {...} in the Ellawy file.";
			var result = new LevelBin();
			result.name = Std.string(field(raw, "name", stage));
			result.stage = Std.string(field(raw, "stage", stage));
			result.worldWidth = Std.int(field(raw, "worldWidth", 1920));
			result.groundY = Std.int(field(raw, "groundY", 520));
			result.music = Std.string(field(raw, "music", ""));
			result.cameraZoom = Std.int(field(raw, "cameraZoom", 1000));
			result.cameraDeadzoneWidth = Std.int(field(raw, "cameraDeadzoneWidth", 200));
			result.cameraDeadzoneHeight = Std.int(field(raw, "cameraDeadzoneHeight", 200));
			result.nextStage = Std.string(field(raw, "nextStage", ""));
			var player = field(raw, "player", null);
			result.playerX = Std.int(field(player, "x", 160));
			result.playerY = Std.int(field(player, "y", -1));
			var goal = field(raw, "goal", null);
			if (goal != null)
			{
				result.goalX = Std.int(field(goal, "x", -1));
				result.goalY = Std.int(field(goal, "y", -1));
			}
			var backgrounds:Array<Dynamic> = cast field(raw, "backgrounds", []);
			if (backgrounds != null) for (item in backgrounds)
				result.backgrounds.push({
					image:Std.string(field(item, "image", "")),
					x:Std.int(field(item, "x", 0)), y:Std.int(field(item, "y", 0)),
					scrollX:Std.int(field(item, "scrollX", 1000)), scrollY:Std.int(field(item, "scrollY", 1000)),
					scaleX:Std.int(field(item, "scaleX", 1000)), scaleY:Std.int(field(item, "scaleY", 1000)),
					isGround:field(item, "isGround", false) == true,
					isMultiple:field(item, "isMultiple", false) == true,
					multipleCount:Std.int(field(item, "multipleCount", 0))
				});

			var items:Array<Dynamic> = cast field(raw, "items", []);
			if (items != null) for (item in items) result.flashes.push({x:Std.int(field(item, "x", 0)), y:Std.int(field(item, "y", 0)), value:Std.int(field(item, "value", 1))});

			var platforms:Array<Dynamic> = cast field(raw, "platforms", []);
			if (platforms != null) for (item in platforms)
				result.platforms.push({x:Std.int(field(item, "x", 0)), y:Std.int(field(item, "y", 0)), w:Std.int(field(item, "w", 64)), h:Std.int(field(item, "h", 32))});
			return result;
		}
		catch (e:Dynamic) { trace("[StageData] Could not parse Ellawy level " + stage + ": " + Std.string(e)); }
		return null;
	}

	public static function getStageFile(stageName:String, act:Int):BINValue
	{
		var relative = "levels/" + stageName + "/Act" + act + ".bin";
		var path = Paths.getSharedPath(relative);

		try
		{
			#if sys
			#if MODS_ALLOWED
			var modPath = Paths.modFolders(relative);
			if (FileSystem.exists(modPath)) return BIN.read(modPath);
			#end
			if (FileSystem.exists(path)) return BIN.read(path);
			#end
			if (Assets.exists(path))
			{
				var bytes = Assets.getBytes(path);
				if (bytes != null) return BIN.parse(bytes);
			}
		}
		catch (e:Dynamic)
		{
			trace("[StageData] Failed to load " + relative + ": " + Std.string(e));
		}
		return null;
	}

	/** Load external image files referenced by the Ellawy level. */
	public static function addLevelImages(stageName:String, group:FlxTypedGroup<FlxSprite>, levelData:LevelBin = null):FlxSprite
	{
		groundSprite = null; floorCollider = null; hasPackedLevelAssets = false; hasLoadedLevelImages = false;
		if (group == null || levelData == null) return null;
		for (data in levelData.backgrounds)
		{
			var imageKey = data.image;
			if (imageKey == null || imageKey.length == 0) continue;
			if (imageKey.toLowerCase().endsWith(".png")) imageKey = imageKey.substr(0, imageKey.length - 4);
			try
			{
				var sprite:FlxSprite;
				if (data.isMultiple)
				{
					// FlxBackdrop repeats horizontally forever; no copy count or world-width limit.
					var backdrop = new FlxBackdrop();
					backdrop.loadGraphic(Paths.image(imageKey));
					backdrop.repeatAxes = FlxAxes.X;
					sprite = backdrop;
				}
				else
				{
					sprite = new FlxSprite();
					sprite.loadGraphic(Paths.image(imageKey));
				}
				sprite.setPosition(data.x, data.y);
				sprite.scrollFactor.set(data.scrollX / 1000, data.scrollY / 1000);
				sprite.scale.set(Math.max(0.01, data.scaleX / 1000), Math.max(0.01, data.scaleY / 1000));
				sprite.updateHitbox();
				sprite.allowCollisions = flixel.util.FlxDirectionFlags.NONE;
				group.add(sprite);
				hasLoadedLevelImages = true;

				if (data.isGround && floorCollider == null)
				{
					groundSprite = sprite;
					var floorWidth = Std.int(Math.max(levelData.worldWidth, data.x + sprite.width));
					floorCollider = new FlxSprite(0, sprite.y);
					floorCollider.makeGraphic(floorWidth, 16, FlxColor.TRANSPARENT);
					floorCollider.visible = false;
					floorCollider.immovable = true;
					floorCollider.allowCollisions = flixel.util.FlxDirectionFlags.UP;
				}
			}
			catch (e:Dynamic) trace("[StageData] Missing level image " + imageKey + ": " + Std.string(e));
		}
		return floorCollider;
	}

}


typedef LevelBackgroundData =
{
	var image:String;
	var x:Int;
	var y:Int;
	var scrollX:Int;
	var scrollY:Int;
	var scaleX:Int;
	var scaleY:Int;
	var isGround:Bool;
	var isMultiple:Bool;
	var multipleCount:Int;
}

typedef LevelFlashData =
{
	var x:Int;
	var y:Int;
	var value:Int;
}

/** One-way solid block (solid from above only), placed by the level editor. */
typedef LevelPlatformData =
{
	var x:Int;
	var y:Int;
	var w:Int;
	var h:Int;
}


class LevelBin
{
	public static inline var GOAL_W:Int = 24;
	public static inline var GOAL_H:Int = 96;

	public function new() {}

	public var name:String = "NewLevel";
	public var stage:String = "";
	public var groundY:Int = 520;
	public var worldWidth:Int = 1920;
	public var music:String = "";
	public var playerX:Int = 500;
	public var playerY:Int = -1;
	public var goalX:Int = -1;
	public var goalY:Int = -1;
	public var cameraZoom:Int = 1000;
	public var cameraDeadzoneWidth:Int = 200;
	public var cameraDeadzoneHeight:Int = 200;
	public var nextStage:String = "";
	public var backgrounds:Array<LevelBackgroundData> = [];
	public var flashes:Array<LevelFlashData> = [];
	public var platforms:Array<LevelPlatformData> = [];

	/** Deep copy (used by the editor's undo/redo). */
	public function clone():LevelBin
	{
		var c = new LevelBin();
		c.name = name; c.stage = stage; c.groundY = groundY; c.worldWidth = worldWidth; c.music = music;
		c.playerX = playerX; c.playerY = playerY; c.goalX = goalX; c.goalY = goalY;
		c.cameraZoom = cameraZoom; c.cameraDeadzoneWidth = cameraDeadzoneWidth; c.cameraDeadzoneHeight = cameraDeadzoneHeight;
		c.nextStage = nextStage;
		for (b in backgrounds)
			c.backgrounds.push({image:b.image, x:b.x, y:b.y, scrollX:b.scrollX, scrollY:b.scrollY, scaleX:b.scaleX, scaleY:b.scaleY, isGround:b.isGround, isMultiple:b.isMultiple, multipleCount:b.multipleCount});
		for (f in flashes) c.flashes.push({x:f.x, y:f.y, value:f.value});
		for (p in platforms) c.platforms.push({x:p.x, y:p.y, w:p.w, h:p.h});
		return c;
	}

	public static function load(stage:String):LevelBin
	{
		var hasEllawyFile = StageData.hasEllawyLevelFile(stage);
		var scriptLevel = StageData.loadEllawyLevel(stage);
		if (scriptLevel != null) { StageData.loadedFromEllawy = true; return scriptLevel; }
		StageData.loadedFromEllawy = false;
		// Never hide a broken primary Ellawy file by silently loading an unrelated legacy BIN.
		if (hasEllawyFile) { trace("[LevelBin] Ellawy level exists but could not be parsed: " + stage); return null; }
		// Legacy fallback is only for stages that do not have an Ellawy source file.
		var relative = "levels/" + stage + "/" + stage + ".bin";
		var path = StageData.getLevelAssetPath(stage, StageData.currentAct, stage + ".bin");
		var result = new LevelBin();
		result.name = stage;
		result.stage = stage;
		try
		{
			var bytes:Bytes = null;
			#if sys
			if (FileSystem.exists(path)) bytes = File.getBytes(path);
			#end
			if (bytes == null && Assets.exists(path)) bytes = Assets.getBytes(path);
			if (bytes == null) { trace("[LevelBin] Missing " + relative); return null; }
			// Legacy .bin contains only the old binary level document.
			var parsed = BIN.parse(bytes);
			if (parsed == null || !parsed.isObject()) throw "Unsupported stage BIN format";
			var root = parsed.asObject();
			result.name = root.get("name").asString(stage);
			result.stage = root.get("stage").asString(stage);
			result.worldWidth = root.get("worldWidth").asInt(result.worldWidth);
			result.groundY = root.get("groundY").asInt(result.groundY);
			if (result.worldWidth < 640) result.worldWidth = 1920;
			result.music = root.get("music").asString("");
			result.cameraZoom = root.get("cameraZoom").asInt(1000);
			result.cameraDeadzoneWidth = root.get("cameraDeadzoneWidth").asInt(200);
			result.cameraDeadzoneHeight = root.get("cameraDeadzoneHeight").asInt(200);
			result.nextStage = root.get("nextStage").asString("");
			var player = root.get("player").asObject();
			if (player != null) { result.playerX = player.get("x").asInt(result.playerX); result.playerY = player.get("y").asInt(result.playerY); }
			var backgroundArray = root.get("backgrounds").asArray();
			if (backgroundArray != null) for (i in 0...backgroundArray.length)
			{
				var item = backgroundArray.get(i).asObject();
				if (item == null) continue;
				var image = item.get("image").asString("");
				if (image == "") continue;
				result.backgrounds.push({image:image, x:item.get("x").asInt(0), y:item.get("y").asInt(0), scrollX:item.get("scrollX").asInt(1000), scrollY:item.get("scrollY").asInt(1000), scaleX:item.get("scaleX").asInt(1000), scaleY:item.get("scaleY").asInt(1000), isGround:item.get("isGround").asInt(0) != 0, isMultiple:item.get("isMultiple").asInt(0) != 0, multipleCount:item.get("multipleCount").asInt(0)});
			}
			var flashArray = root.get("flashes").asArray();
			if (flashArray != null) for (i in 0...flashArray.length)
			{
				var item = flashArray.get(i).asObject();
				if (item == null) continue;
				result.flashes.push({x:item.get("x").asInt(0), y:item.get("y").asInt(0), value:item.get("value").asInt(1)});
			}
			return result;
		}
		catch (e:Dynamic) { trace("[LevelBin] Failed to parse " + relative + ": " + Std.string(e)); return null; }
	}

	public function addBackgrounds(group:FlxTypedGroup<FlxSprite>):Void
	{
		if (group == null) return;
		for (data in backgrounds)
		{
			var sprite = new FlxSprite(data.x, data.y);
			var imageKey = data.image;
			if (imageKey.toLowerCase().endsWith(".png")) imageKey = imageKey.substr(0, imageKey.length - 4);
			sprite.loadGraphic(Paths.image(imageKey));
			sprite.scrollFactor.set(data.scrollX / 1000, data.scrollY / 1000);
			sprite.scale.set(Math.max(0.01, data.scaleX / 1000), Math.max(0.01, data.scaleY / 1000));
			sprite.updateHitbox();
			sprite.allowCollisions = flixel.util.FlxDirectionFlags.NONE;
			group.add(sprite);
			StageData.hasLoadedLevelImages = true;
		}
	}

	public function addFlashes(group:FlxTypedGroup<FlxSprite>):Void
	{
		if (group == null) return;
		for (data in flashes)
		{
			var sprite = new FlxSprite(data.x, data.y);
			sprite.makeGraphic(18, 18, 0xFFFFD700);
			sprite.ID = data.value;
			group.add(sprite);
		}
	}
}
