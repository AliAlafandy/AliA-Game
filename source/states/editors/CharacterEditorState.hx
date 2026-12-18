package states.editors;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.group.FlxGroup.FlxTypedGroup;
import mobile.TouchUtil;
import flixel.ui.AUIBox;
import flixel.ui.AUIButton;
#if sys
import sys.FileSystem;
import sys.io.File;
#end
using StringTools;

/**
 * Character + Animation workspace in one screen.
 *   CHARACTER mode: pick a character file, preview scale / flip, save.
 *   ANIMATION mode: pick an animation of that character, change FPS / loop, add / remove, save.
 * Switch mode with the MODE button or TAB. Replaces the separate AnimationEditorState.
 */
class CharacterEditorState extends GameState
{
	private static inline var MODE_CHARACTER:Int = 0;
	private static inline var MODE_ANIMATION:Int = 1;

	private var mode:Int = MODE_CHARACTER;
	private var paths:Array<String> = [];
	private var selectedFile:Int = 0;
	private var selectedAnimation:Int = 0;
	private var characterData:Dynamic;
	private var animations:Array<Dynamic> = [];
	private var rows:FlxTypedGroup<FlxSprite>;
	private var rowLabels:FlxTypedGroup<FlxText>;
	private var listBox:AUIBox;
	private var listTitle:FlxText;
	private var preview:FlxSprite;
	private var nameLabel:FlxText;
	private var details:FlxText;
	private var status:FlxText;
	private var modeButton:AUIButton;
	private var charButtons:Array<AUIButton> = [];
	private var animButtons:Array<AUIButton> = [];
	private var previewScale:Float = 1;
	private var previewFlip:Bool = false;
	private var fps:Int = 24;
	private var loop:Bool = true;
	private var previewX:Float;
	private var previewY:Float;
	private var rowOffset:Int = 0;

	public function new():Void super();

	override public function create():Void
	{
		super.create();
		FlxG.camera.bgColor = 0xFF101722;
		add(new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xFF101722));
		add(new FlxSprite(0, 0).makeGraphic(FlxG.width, 54, 0xFF263449));
		var title = new FlxText(16, 14, FlxG.width - 32, "CHARACTER / ANIMATION WORKSPACE", 21);
		title.setFormat(null, 21, FlxColor.WHITE, LEFT);
		add(title);

		var leftW = Std.int(FlxG.width * 0.34);
		listBox = new AUIBox(10, 64, leftW, FlxG.height - 130, "");
		add(listBox);
		listTitle = new FlxText(20, 68, leftW - 20, "CHARACTERS", 12);
		listTitle.setFormat(null, 12, 0xFFB7C5D8, LEFT);
		add(listTitle);
		add(new AUIBox(leftW + 20, 64, FlxG.width - leftW - 30, FlxG.height - 130, "PREVIEW"));
		rows = new FlxTypedGroup<FlxSprite>();
		rowLabels = new FlxTypedGroup<FlxText>();
		add(rows);
		add(rowLabels);

		previewX = leftW + (FlxG.width - leftW) * 0.5;
		previewY = FlxG.height * 0.36;
		preview = new FlxSprite();
		add(preview);

		nameLabel = new FlxText(leftW + 34, FlxG.height - 190, FlxG.width - leftW - 50, "", 16);
		nameLabel.setFormat(null, 16, FlxColor.WHITE, LEFT);
		add(nameLabel);
		details = new FlxText(leftW + 34, FlxG.height - 164, FlxG.width - leftW - 50, "", 12);
		details.setFormat(null, 12, 0xFFB7C5D8, LEFT);
		add(details);
		status = new FlxText(14, FlxG.height - 24, FlxG.width - 28, "", 11);
		status.setFormat(null, 11, 0xFF9EADC2, CENTER);
		add(status);

		var y:Float = FlxG.height - 58;
		var x:Float = 14;
		modeButton = new AUIButton(x, y, 118, 28, "MODE: CHARACTER", toggleMode);
		add(modeButton);

		// character mode buttons
		var cx:Float = x + 126;
		charButtons.push(addButton(cx, y, "SCALE -", function() adjustScale(-0.05)));
		charButtons.push(addButton(cx + 90, y, "SCALE +", function() adjustScale(0.05)));
		charButtons.push(addButton(cx + 180, y, "FLIP", function() { previewFlip = !previewFlip; refreshPreview(); }));
		charButtons.push(addButton(cx + 270, y, "SAVE", save));
		charButtons.push(addButton(cx + 360, y, "< CHAR", function() loadCharacter(selectedFile - 1)));
		charButtons.push(addButton(cx + 450, y, "CHAR >", function() loadCharacter(selectedFile + 1)));

		// animation mode buttons
		animButtons.push(addButton(cx, y, "FPS -", function() changeFPS(-1)));
		animButtons.push(addButton(cx + 90, y, "FPS +", function() changeFPS(1)));
		animButtons.push(addButton(cx + 180, y, "LOOP", toggleLoop));
		animButtons.push(addButton(cx + 270, y, "ADD", addAnimation));
		animButtons.push(addButton(cx + 360, y, "REMOVE", removeAnimation));
		animButtons.push(addButton(cx + 450, y, "SAVE", save));
		animButtons.push(addButton(cx + 540, y, "< CHAR", function() loadCharacter(selectedFile - 1)));
		animButtons.push(addButton(cx + 630, y, "CHAR >", function() loadCharacter(selectedFile + 1)));

		scan();
		if (paths.length > 0) loadCharacter(0);
		else status.text = "No character definition files found.";
		applyMode();

		#if mobile
		addCustomDPad('NONE', 'BACK');
		addCustomDPadCam();
		#end
	}

	private function addButton(x:Float, y:Float, label:String, callback:Void->Void):AUIButton
	{
		var button = new AUIButton(x, y, 84, 28, label, callback);
		add(button);
		return button;
	}

	private function toggleMode():Void
	{
		mode = mode == MODE_CHARACTER ? MODE_ANIMATION : MODE_CHARACTER;
		applyMode();
	}

	private function applyMode():Void
	{
		var anim:Bool = mode == MODE_ANIMATION;
		for (b in charButtons) { b.visible = !anim; b.active = !anim; }
		for (b in animButtons) { b.visible = anim; b.active = anim; }
		modeButton.caption.text = anim ? "MODE: ANIMATION" : "MODE: CHARACTER";
		listTitle.text = anim ? "ANIMATIONS" : "CHARACTERS";
		status.text = anim
			? "UP/DOWN Animation | LEFT/RIGHT FPS | L Loop | N Add | DEL Remove | S Save | TAB Character mode | BACK Return"
			: "UP/DOWN Character | LEFT/RIGHT Scale | F Flip | S Save | TAB Animation mode | BACK Return";
		refreshList();
		refreshPreview();
	}

	// ---------------------------------------------------------------- files

	private function scan():Void
	{
		paths = [];
		#if sys
		#if MODS_ALLOWED
		var root = Paths.mods();
		if (FileSystem.exists(root))
			for (mod in FileSystem.readDirectory(root))
			{
				var folder = haxe.io.Path.join([root, mod, "characters"]);
				if (FileSystem.exists(folder) && FileSystem.isDirectory(folder)) scanDirectory(folder);
			}
		#end
		var shared = Paths.getSharedPath() + "characters/";
		if (FileSystem.exists(shared) && FileSystem.isDirectory(shared)) scanDirectory(shared);
		#end
		paths.sort(Reflect.compare);
	}

	private function scanDirectory(folder:String):Void
	{
		#if sys
		for (entry in FileSystem.readDirectory(folder))
		{
			var full = haxe.io.Path.join([folder, entry]);
			if (FileSystem.isDirectory(full)) scanDirectory(full);
			else if (entry.toLowerCase().endsWith(".json") && !paths.contains(full)) paths.push(full);
		}
		#end
	}

	private function pathToName(path:String):String
	{
		var parts = path.split("/");
		return parts.length > 0 ? parts[parts.length - 1] : path;
	}

	private function loadCharacter(index:Int):Void
	{
		if (paths.length == 0) return;
		selectedFile = FlxMath.wrap(index, 0, paths.length - 1);
		#if sys
		try
		{
			characterData = haxe.Json.parse(File.getContent(paths[selectedFile]));
			var raw:Dynamic = Reflect.field(characterData, "anim");
			animations = raw == null ? [] : cast raw;
			selectedAnimation = 0;
			previewScale = 1;
			previewFlip = false;
			var characterName = Reflect.field(characterData, "charName");
			nameLabel.text = characterName == null ? pathToName(paths[selectedFile]) : Std.string(characterName);
			refreshList();
			refreshPreview();
		}
		catch (e:Dynamic)
		{
			status.text = "Could not load character: " + Std.string(e);
			characterData = null;
			animations = [];
		}
		#end
	}

	// ---------------------------------------------------------------- list

	private function listCount():Int
	{
		return mode == MODE_CHARACTER ? paths.length : animations.length;
	}

	private function listSelected():Int
	{
		return mode == MODE_CHARACTER ? selectedFile : selectedAnimation;
	}

	private function refreshList():Void
	{
		rows.clear();
		rowLabels.clear();
		var rowH = 32;
		var leftW = Std.int(FlxG.width * 0.34);
		var maxRows = Std.int((FlxG.height - 172) / rowH);
		var sel = listSelected();
		var count = listCount();
		rowOffset = Std.int(Math.max(0, Math.min(sel - maxRows + 1, count - maxRows)));
		for (i in rowOffset...Std.int(Math.min(count, rowOffset + maxRows)))
		{
			var y = 102 + (i - rowOffset) * rowH;
			rows.add(new FlxSprite(16, y).makeGraphic(leftW - 12, 28, i == sel ? 0xFF315A7C : 0xFF243244));
			var name = mode == MODE_CHARACTER
				? haxe.io.Path.withoutExtension(pathToName(paths[i]))
				: fieldString(animations[i], "name", "Animation " + i);
			var label = new FlxText(25, y + 6, leftW - 30, name, 11);
			label.setFormat(null, 11, FlxColor.WHITE, LEFT);
			rowLabels.add(label);
		}
	}

	private function selectRow(index:Int):Void
	{
		if (mode == MODE_CHARACTER) loadCharacter(index);
		else if (index >= 0 && index < animations.length) { selectedAnimation = index; refreshList(); refreshPreview(); }
	}

	// ---------------------------------------------------------------- preview

	private function refreshPreview():Void
	{
		if (preview != null) { remove(preview, true); preview.destroy(); }
		preview = new FlxSprite();

		var index = mode == MODE_ANIMATION ? selectedAnimation : 0;
		if (animations.length > 0 && index >= 0 && index < animations.length && paths.length > 0)
		{
			var data = animations[index];
			var image = fieldString(data, "image", "");
			var prefix = fieldString(data, "prefix", "");
			var charFolder = haxe.io.Path.withoutDirectory(haxe.io.Path.directory(paths[selectedFile]));
			var asset = "characters/" + charFolder + "/" + image;
			fps = fieldInt(data, "fps", 24);
			loop = fieldBool(data, "loop", true);
			try
			{
				preview.frames = Paths.getSparrowAtlas(asset);
				var indices:Dynamic = Reflect.field(data, "indices");
				if (indices != null && Std.isOfType(indices, Array) && (cast indices:Array<Dynamic>).length > 0)
				{
					var frames:Array<Int> = [];
					for (value in (cast indices:Array<Dynamic>)) frames.push(Std.int(value));
					preview.animation.addByIndices("selected", prefix, frames, "", fps, loop);
				}
				else preview.animation.addByPrefix("selected", prefix, fps, loop);
				preview.animation.play("selected");
			}
			catch (e:Dynamic)
			{
				preview.makeGraphic(72, 96, 0xFF55CCFF);
				status.text = "Atlas/prefix unavailable: " + asset + " / " + prefix;
			}
			var scaleValue = fieldFloat(data, "scale", 1) * (mode == MODE_CHARACTER ? previewScale : 1);
			preview.scale.set(scaleValue, scaleValue);
			preview.flipX = previewFlip;
			details.text = mode == MODE_CHARACTER
				? "Character definition  |  " + animations.length + " animations  |  preview scale " + Std.int(previewScale * 100) + "%"
				: "Name: " + fieldString(data, "name", "") + "   Atlas: " + image + "   Prefix: " + prefix
					+ "\nFPS: " + fps + "     Loop: " + (loop ? "ON" : "OFF")
					+ "     Offset: " + arrayValue(data, "offsets", 0) + ", " + arrayValue(data, "offsets", 1) + "     Scale: " + fieldFloat(data, "scale", 1);
		}
		else
		{
			preview.makeGraphic(70, 100, 0xFF55CCFF);
			details.text = "No animations in this character definition.";
		}
		preview.updateHitbox();
		preview.x = previewX - preview.width * 0.5;
		preview.y = previewY - preview.height * 0.5;
		add(preview);
	}

	// ---------------------------------------------------------------- edit actions

	private function adjustScale(amount:Float):Void
	{
		previewScale = Math.max(0.2, Math.min(3, previewScale + amount));
		refreshPreview();
	}

	private function changeFPS(amount:Int):Void
	{
		if (animations.length == 0) return;
		fps = Std.int(Math.max(1, Math.min(120, fps + amount)));
		Reflect.setField(animations[selectedAnimation], "fps", fps);
		refreshPreview();
	}

	private function toggleLoop():Void
	{
		if (animations.length == 0) return;
		loop = !loop;
		Reflect.setField(animations[selectedAnimation], "loop", loop);
		refreshPreview();
	}

	private function addAnimation():Void
	{
		if (characterData == null) return;
		var image = "character";
		if (animations.length > 0) image = fieldString(animations[0], "image", image);
		var name = "newAnimation" + animations.length;
		animations.push({name: name, image: image, prefix: name, offsets: [0, 0], loop: true, scale: 1, fps: 24, indices: []});
		selectedAnimation = animations.length - 1;
		refreshList();
		refreshPreview();
		status.text = "Created " + name + ". Set its prefix in the character json, then SAVE.";
	}

	private function removeAnimation():Void
	{
		if (selectedAnimation < 0 || selectedAnimation >= animations.length) return;
		var removed = fieldString(animations[selectedAnimation], "name", "animation");
		animations.splice(selectedAnimation, 1);
		selectedAnimation = Std.int(Math.max(0, Math.min(selectedAnimation, animations.length - 1)));
		refreshList();
		refreshPreview();
		status.text = "Removed " + removed + ". Press SAVE to keep the change.";
	}

	private function save():Void
	{
		#if sys
		if (characterData == null || paths.length == 0) { status.text = "No character loaded."; return; }
		try
		{
			// character mode: bake the preview scale into the first animation (same as the old Character editor)
			if (mode == MODE_CHARACTER && animations.length > 0 && previewScale != 1)
			{
				var baseScale = fieldFloat(animations[0], "scale", 1);
				Reflect.setField(animations[0], "scale", baseScale * previewScale);
				previewScale = 1;
			}
			Reflect.setField(characterData, "anim", animations);
			File.saveContent(paths[selectedFile], haxe.Json.stringify(characterData, null, "  "));
			refreshPreview();
			status.text = "Saved " + pathToName(paths[selectedFile]);
		}
		catch (e:Dynamic) status.text = "Save failed: " + Std.string(e);
		#end
	}

	private function fieldString(data:Dynamic, key:String, fallback:String):String
	{
		var value = Reflect.field(data, key);
		return value == null ? fallback : Std.string(value);
	}

	private function fieldInt(data:Dynamic, key:String, fallback:Int):Int
	{
		var value = Reflect.field(data, key);
		return value == null ? fallback : Std.int(Std.parseFloat(Std.string(value)));
	}

	private function fieldFloat(data:Dynamic, key:String, fallback:Float):Float
	{
		var value = Reflect.field(data, key);
		return value == null ? fallback : Std.parseFloat(Std.string(value));
	}

	private function fieldBool(data:Dynamic, key:String, fallback:Bool):Bool
	{
		var value = Reflect.field(data, key);
		return value == null ? fallback : value == true || Std.string(value) == "true";
	}

	private function arrayValue(data:Dynamic, key:String, index:Int):String
	{
		var value:Dynamic = Reflect.field(data, key);
		return value != null && (cast value:Array<Dynamic>).length > index ? Std.string((cast value:Array<Dynamic>)[index]) : "0";
	}

	// ---------------------------------------------------------------- input

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);

		#if mobile
		for (i in 0...rows.members.length)
			if (TouchUtil.justPressedOn(rows.members[i]) || TouchUtil.justPressedOn(rowLabels.members[i]))
			{
				selectRow(rowOffset + i);
				return;
			}
		#else
		if (FlxG.mouse.justPressed)
			for (i in 0...rows.members.length)
			{
				var r = rows.members[i];
				if (FlxG.mouse.x >= r.x && FlxG.mouse.x <= r.x + r.width && FlxG.mouse.y >= r.y && FlxG.mouse.y <= r.y + r.height)
				{
					selectRow(rowOffset + i);
					return;
				}
			}
		#end

		if (FlxG.keys.justPressed.TAB) toggleMode();

		if (controls.GAME_UP_P && listCount() > 0) selectRow(FlxMath.wrap(listSelected() - 1, 0, listCount() - 1));
		else if (controls.GAME_DOWN_P && listCount() > 0) selectRow(FlxMath.wrap(listSelected() + 1, 0, listCount() - 1));

		if (mode == MODE_CHARACTER)
		{
			if (controls.GAME_LEFT_P) adjustScale(-0.05);
			else if (controls.GAME_RIGHT_P) adjustScale(0.05);
			if (FlxG.keys.justPressed.F) { previewFlip = !previewFlip; refreshPreview(); }
		}
		else
		{
			if (controls.GAME_LEFT_P) changeFPS(-1);
			else if (controls.GAME_RIGHT_P) changeFPS(1);
			if (FlxG.keys.justPressed.L) toggleLoop();
			if (FlxG.keys.justPressed.N) addAnimation();
			if (FlxG.keys.justPressed.DELETE) removeAnimation();
		}

		if (FlxG.keys.justPressed.S) save();
		if (controls.BACK #if android || FlxG.android.justReleased.BACK #end) GameState.switchState(new EditorState());
	}
}
