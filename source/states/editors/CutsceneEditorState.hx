package states.editors;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.addons.ui.FlxUIInputText;
import flixel.ui.AUIBox;
import flixel.ui.AUIButton;
import mobile.TouchUtil;
import substates.CutsceneSubState;
import substates.CutsceneSubState.CutsceneData;
import substates.CutsceneSubState.CutsceneStep;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

/**
 * Cutscene Editor. A cutscene is a list of steps saved as assets/cutscenes/<name>.json:
 *   dialogue (speaker + text), background (image key), music, sound, wait, fade in/out, shake.
 * Select a step on the left, edit it on the right, press PLAY to preview with CutsceneSubState.
 * Text boxes open the on-screen keyboard on mobile (MobileKeyboard).
 */
class CutsceneEditorState extends GameState
{
	private var data:CutsceneData;
	private var names:Array<String> = [];
	private var selected:Int = 0;
	private var rowOffset:Int = 0;
	private var modified:Bool = false;

	private var rows:FlxTypedGroup<FlxSprite>;
	private var rowLabels:FlxTypedGroup<FlxText>;
	private var nameInput:FlxUIInputText;
	private var valueInput:FlxUIInputText;
	private var value2Input:FlxUIInputText;
	private var valueLabel:FlxText;
	private var value2Label:FlxText;
	private var timeLabel:FlxText;
	private var typeLabel:FlxText;
	private var status:FlxText;
	private var syncing:Bool = false;

	public function new():Void super();

	override public function create():Void
	{
		super.create();
		FlxG.camera.bgColor = 0xFF101722;
		add(new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xFF101722));
		add(new FlxSprite(0, 0).makeGraphic(FlxG.width, 54, 0xFF263449));
		var title = new FlxText(16, 14, FlxG.width - 32, "CUTSCENE EDITOR", 21);
		title.setFormat(null, 21, FlxColor.WHITE, LEFT);
		add(title);

		var leftW = Std.int(FlxG.width * 0.34);
		add(new AUIBox(10, 64, leftW, FlxG.height - 138, "STEPS"));
		add(new AUIBox(leftW + 20, 64, FlxG.width - leftW - 30, FlxG.height - 138, "STEP"));
		rows = new FlxTypedGroup<FlxSprite>();
		rowLabels = new FlxTypedGroup<FlxText>();
		add(rows);
		add(rowLabels);

		var px:Float = leftW + 36;
		var pw:Float = FlxG.width - leftW - 62;

		label(px, 100, "Cutscene name");
		nameInput = new FlxUIInputText(px, 118, Std.int(pw), "", 14);
		add(nameInput);

		typeLabel = label(px, 152, "");
		valueLabel = label(px, 186, "");
		valueInput = new FlxUIInputText(px, 204, Std.int(pw), "", 14);
		add(valueInput);
		value2Label = label(px, 238, "");
		value2Input = new FlxUIInputText(px, 256, Std.int(pw), "", 14);
		add(value2Input);
		timeLabel = label(px, 290, "");

		status = new FlxText(14, FlxG.height - 24, FlxG.width - 28, "", 11);
		status.setFormat(null, 11, 0xFF9EADC2, CENTER);
		add(status);

		var y:Float = FlxG.height - 64;
		var bw:Int = 78;
		var buttons:Array<{l:String, f:Void->Void}> = [
			{l: "ADD", f: addStep}, {l: "REMOVE", f: removeStep}, {l: "UP", f: function() moveStep(-1)}, {l: "DOWN", f: function() moveStep(1)},
			{l: "TYPE >", f: cycleType}, {l: "TIME -", f: function() changeTime(-0.25)}, {l: "TIME +", f: function() changeTime(0.25)},
			{l: "PLAY", f: play}, {l: "SAVE", f: save}, {l: "< FILE", f: function() openFile(-1)}, {l: "FILE >", f: function() openFile(1)}, {l: "NEW", f: newCutscene}
		];
		var cols:Int = Std.int(Math.max(1, Math.floor((FlxG.width - 20) / (bw + 6))));
		for (i in 0...buttons.length)
		{
			var b = buttons[i];
			var bx:Float = 10 + (i % cols) * (bw + 6);
			var by:Float = y - Std.int(i / cols) * 34 + (buttons.length > cols ? 0 : 0);
			add(new AUIButton(bx, by, bw, 28, b.l, b.f));
		}

		names = CutsceneSubState.list();
		if (names.length > 0) openByName(names[0]);
		else newCutscene();

		#if mobile
		addCustomDPad('NONE', 'BACK');
		addCustomDPadCam();
		#end
	}

	private function label(x:Float, y:Float, text:String):FlxText
	{
		var t = new FlxText(x, y, FlxG.width - x - 20, text, 12);
		t.setFormat(null, 12, 0xFFB7C5D8, LEFT);
		add(t);
		return t;
	}

	// ---------------------------------------------------------------- data

	private function newCutscene():Void
	{
		var n = 1;
		while (names.indexOf("Cutscene" + n) >= 0) n++;
		data = {name: "Cutscene" + n, steps: [{type: 'dialogue', value: 'Narrator', value2: 'Hello!', time: 0}]};
		selected = 0;
		modified = true;
		refreshAll();
	}

	private function openByName(name:String):Void
	{
		var loaded = CutsceneSubState.load(name);
		if (loaded == null) { say("Could not load " + name); return; }
		data = loaded;
		if (data.name == null || data.name == "") data.name = name;
		selected = 0;
		modified = false;
		refreshAll();
	}

	private function openFile(dir:Int):Void
	{
		names = CutsceneSubState.list();
		if (names.length == 0) { say("No saved cutscenes yet."); return; }
		var i = names.indexOf(data.name);
		i = i < 0 ? 0 : (i + dir + names.length) % names.length;
		openByName(names[i]);
	}

	private function save():Void
	{
		#if sys
		try
		{
			var name = StringTools.trim(nameInput.text);
			if (name == "") { say("Give the cutscene a name first."); return; }
			data.name = name;
			var dir = CutsceneSubState.folder();
			if (!FileSystem.exists(dir)) FileSystem.createDirectory(dir);
			File.saveContent(dir + name + ".json", haxe.Json.stringify(data, null, "  "));
			modified = false;
			names = CutsceneSubState.list();
			say("Saved " + dir + name + ".json");
		}
		catch (e:Dynamic) say("Save failed: " + Std.string(e));
		#else
		say("Saving needs a desktop/mobile file system.");
		#end
	}

	private function play():Void
	{
		readInputs();
		openSubState(new CutsceneSubState(data, function() say("Preview finished.")));
	}

	private function current():CutsceneStep
	{
		return (data != null && selected >= 0 && selected < data.steps.length) ? data.steps[selected] : null;
	}

	private function addStep():Void
	{
		data.steps.insert(selected + 1, {type: 'dialogue', value: '', value2: '', time: 0});
		selected = selected + 1;
		modified = true;
		refreshAll();
	}

	private function removeStep():Void
	{
		if (current() == null) return;
		data.steps.splice(selected, 1);
		selected = Std.int(Math.max(0, Math.min(selected, data.steps.length - 1)));
		modified = true;
		refreshAll();
	}

	private function moveStep(dir:Int):Void
	{
		var j = selected + dir;
		if (current() == null || j < 0 || j >= data.steps.length) return;
		var tmp = data.steps[selected];
		data.steps[selected] = data.steps[j];
		data.steps[j] = tmp;
		selected = j;
		modified = true;
		refreshAll();
	}

	private function cycleType():Void
	{
		var s = current();
		if (s == null) return;
		readInputs();
		var i = CutsceneSubState.TYPES.indexOf(s.type);
		s.type = CutsceneSubState.TYPES[(i + 1) % CutsceneSubState.TYPES.length];
		if (s.type == 'fade' && s.value != 'in' && s.value != 'out') s.value = 'out';
		if ((s.type == 'wait' || s.type == 'fade' || s.type == 'shake') && s.time <= 0) s.time = 1;
		modified = true;
		refreshAll();
	}

	private function changeTime(d:Float):Void
	{
		var s = current();
		if (s == null) return;
		s.time = Math.max(0, Math.round((s.time + d) * 100) / 100);
		modified = true;
		refreshAll();
	}

	private function say(t:String):Void
	{
		status.text = t;
	}

	// ---------------------------------------------------------------- ui sync

	private function readInputs():Void
	{
		if (syncing) return;
		var s = current();
		if (s == null) return;
		if (s.value != valueInput.text || s.value2 != value2Input.text) modified = true;
		s.value = valueInput.text;
		s.value2 = value2Input.text;
		if (data != null) data.name = nameInput.text;
	}

	private function refreshAll():Void
	{
		syncing = true;
		var s = current();
		nameInput.text = data.name;
		valueInput.text = s != null ? (s.value == null ? "" : s.value) : "";
		value2Input.text = s != null ? (s.value2 == null ? "" : s.value2) : "";
		syncing = false;

		var type = s != null ? s.type : "-";
		typeLabel.text = "Type: " + type.toUpperCase() + "   (TYPE > changes it)";
		var vLabel = "Value";
		var v2Label = "";
		switch (type)
		{
			case 'dialogue': vLabel = "Speaker"; v2Label = "Dialogue text";
			case 'background': vLabel = "Background image key (e.g. cutscenes/bg1)";
			case 'music': vLabel = "Music key";
			case 'sound': vLabel = "Sound key";
			case 'fade': vLabel = "Fade direction: in / out";
			default: vLabel = "(not used)";
		}
		valueLabel.text = vLabel;
		value2Label.text = v2Label;
		value2Input.visible = value2Label.visible = type == 'dialogue';
		value2Input.active = type == 'dialogue';
		timeLabel.text = "Time: " + (s != null ? s.time : 0) + " s" + (type == 'wait' || type == 'fade' || type == 'shake' ? "" : "   (used by wait / fade / shake)");

		refreshList();
	}

	private function refreshList():Void
	{
		rows.clear();
		rowLabels.clear();
		var rowH = 32;
		var leftW = Std.int(FlxG.width * 0.34);
		var maxRows = Std.int((FlxG.height - 190) / rowH);
		rowOffset = Std.int(Math.max(0, Math.min(selected - maxRows + 1, data.steps.length - maxRows)));
		for (i in rowOffset...Std.int(Math.min(data.steps.length, rowOffset + maxRows)))
		{
			var y = 100 + (i - rowOffset) * rowH;
			rows.add(new FlxSprite(16, y).makeGraphic(leftW - 12, 28, i == selected ? 0xFF315A7C : 0xFF243244));
			var st = data.steps[i];
			var summary = (i + 1) + ". " + st.type + (st.type == 'dialogue' ? ": " + st.value : (st.value != null && st.value != "" ? ": " + st.value : ""));
			var l = new FlxText(25, y + 6, leftW - 30, summary, 11);
			l.setFormat(null, 11, FlxColor.WHITE, LEFT);
			rowLabels.add(l);
		}
	}

	private function selectRow(i:Int):Void
	{
		if (i < 0 || i >= data.steps.length) return;
		readInputs();
		selected = i;
		refreshAll();
	}

	private function typingNow():Bool
	{
		return nameInput.hasFocus || valueInput.hasFocus || value2Input.hasFocus;
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);
		readInputs();

		#if mobile
		for (i in 0...rows.members.length)
			if (TouchUtil.justPressedOn(rows.members[i]) || TouchUtil.justPressedOn(rowLabels.members[i])) { selectRow(rowOffset + i); return; }
		#else
		if (FlxG.mouse.justPressed)
			for (i in 0...rows.members.length)
			{
				var r = rows.members[i];
				if (FlxG.mouse.x >= r.x && FlxG.mouse.x <= r.x + r.width && FlxG.mouse.y >= r.y && FlxG.mouse.y <= r.y + r.height) { selectRow(rowOffset + i); return; }
			}
		#end

		if (typingNow()) return; // never trigger shortcuts while typing

		if (controls.GAME_UP_P) selectRow(selected - 1);
		else if (controls.GAME_DOWN_P) selectRow(selected + 1);
		if (FlxG.keys.justPressed.S) save();

		if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
		{
			if (modified && FlxG.keys.pressed.SHIFT == false && status.text != "Unsaved changes! BACK again to leave.")
			{
				say("Unsaved changes! BACK again to leave.");
				return;
			}
			GameState.switchState(new EditorState());
		}
	}
}
