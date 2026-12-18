package states.menus;

import states.MenuState;
import substates.GameplaySettingsSubState;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import flixel.util.FlxSave;
import data.backend.StageData;
import states.PlayState;
import states.menus.CharacterState;

class SelectState extends GameState
{
	private static inline var SLOT_COUNT:Int = 8;

	private var selected:Int = 0;
	private var deleting:Bool = false;
	private var pendingDelete:Int = -1;
	private var saveStatus:String = "";
	private var staticSave:FlxSave;
	private var busy:Bool = false;

	private var t:FlxText;
	private var statusText:FlxText;

	#if mobile
	public var manager:MobileInputManager;
	#end

	public function new():Void
	{
		super();
		#if mobile
		manager = new MobileInputManager();
		#end
	}

	override public function create()
	{
		super.create();

		var bg:FlxSprite = new FlxSprite(0, 0).loadGraphic(Paths.image('menus/background'));
		add(bg);

		t = new FlxText(0, 0, 0, "", 24);
		t.setFormat(null, 24, FlxColor.WHITE, CENTER);
		add(t);

		statusText = new FlxText(0, FlxG.height - 54, FlxG.width, "", 16);
		statusText.setFormat(null, 16, FlxColor.YELLOW, CENTER, OUTLINE, FlxColor.BLACK);
		add(statusText);

		staticSave = new FlxSave();
		refresh();

		if (FlxG.sound.music == null || !FlxG.sound.music.playing)
			FlxG.sound.playMusic(Paths.music('menus/menu'), 1, true);
		else
			FlxG.sound.music.resume();

		#if mobile
		if (ClientPrefs.data.debugSecret)
			addCustomDPad('EXITE', 'E-MENU');
		else
			addCustomDPad('EXITE', 'MENU');
		addCustomDPadCam();
		#end
	}

	private inline function rowCount():Int return SLOT_COUNT + 2;
	private inline function deleteRow():Int return SLOT_COUNT + 1;

	private function slotName(slot:Int):String return 'Save Game' + slot;

	private function bindSlot(slot:Int):Bool
	{
		if (staticSave == null) staticSave = new FlxSave();
		staticSave.close();
		return staticSave.bind(slotName(slot));
	}

	private function slotUsed(slot:Int):Bool
	{
		var used:Bool = false;
		if (bindSlot(slot)) used = staticSave.data.exists == true && staticSave.data.stage != null;
		staticSave.close();
		return used;
	}

	private function slotLabel(slot:Int):String
	{
		var label:String = 'NEW GAME ' + slot;
		if (bindSlot(slot))
		{
			if (staticSave.data.exists == true && staticSave.data.stage != null)
			{
				var character:String = staticSave.data.character != null ? Std.string(staticSave.data.character) : '?';
				var act:Int = staticSave.data.act != null ? Std.int(staticSave.data.act) : 1;
				label = 'SLOT ' + slot + ': ' + character + ' - ' + staticSave.data.stage + ' ACT ' + act;
			}
		}
		staticSave.close();
		return label;
	}

	private function rowLabel(row:Int):String
	{
		if (row == 0) return 'NO SAVE';
		if (row == deleteRow()) return deleting ? 'DELETE: CHOOSE A SLOT' : 'DELETE';
		return slotLabel(row);
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (busy) return;

		if (controls.UI_UP_P) { selected = (selected - 1 + rowCount()) % rowCount(); FlxG.sound.play(Paths.sound('scroll_sound')); refresh(); }
		if (controls.UI_DOWN_P) { selected = (selected + 1) % rowCount(); FlxG.sound.play(Paths.sound('scroll_sound')); refresh(); }

		#if mobile
		for (touch in FlxG.touches.list)
		{
			if (!touch.justPressed) continue;
			var lineH:Float = t.height / (rowCount() + 2);
			var row:Int = Std.int((touch.y - t.y) / lineH) - 2;
			if (row >= 0 && row < rowCount())
			{
				if (row == selected) openSelectedSave();
				else { selected = row; FlxG.sound.play(Paths.sound('scroll_sound')); refresh(); }
				break;
			}
		}
		#else
		if (FlxG.mouse.justPressed)
		{
			var lineH:Float = t.height / (rowCount() + 2);
			var row:Int = Std.int((FlxG.mouse.y - t.y) / lineH) - 2;
			if (row >= 0 && row < rowCount())
			{
				if (row == selected) openSelectedSave();
				else { selected = row; FlxG.sound.play(Paths.sound('scroll_sound')); refresh(); }
			}
		}
		#end

		if (controls.ACCEPT) openSelectedSave();

		if (controls.BACK)
		{
			if (deleting || pendingDelete >= 0)
			{
				deleting = false;
				pendingDelete = -1;
				saveStatus = 'Delete cancelled';
				refresh();
			}
			else
			{
				FlxG.sound.play(Paths.sound('cancel_sound'));
				GameState.switchState(new MenuState());
			}
		}

		if (ClientPrefs.data.debugSecret)
		{
			if (FlxG.keys.justPressed.E #if mobile || customDPad.powerButton.justPressed #end)
				openSubState(new GameplaySettingsSubState());
		}
	}

	private function startAfterDelay(next:Void->Void):Void
	{
		busy = true;
		new FlxTimer().start(0.15, function(tmr:FlxTimer) next());
	}

	private function openSelectedSave():Void
	{
		if (selected == deleteRow())
		{
			FlxG.sound.play(Paths.sound('confirm_sound'));
			deleting = !deleting;
			pendingDelete = -1;
			saveStatus = deleting ? 'Choose the slot to delete' : 'Delete cancelled';
			refresh();
			return;
		}

		if (selected == 0)
		{
			FlxG.sound.play(Paths.sound('confirm_sound'));
			deleting = false;
			PlayState.newGame();
			PlayState.saveSlot = 0;
			PlayState.noSave = true;
			startAfterDelay(function() GameState.switchState(new CharacterState()));
			return;
		}

		var slot:Int = selected;

		if (deleting)
		{
			if (!slotUsed(slot))
			{
				FlxG.sound.play(Paths.sound('cancel_sound'));
				saveStatus = 'Slot $slot is already empty';
				refresh();
				return;
			}
			if (pendingDelete != slot)
			{
				FlxG.sound.play(Paths.sound('scroll_sound'));
				pendingDelete = slot;
				saveStatus = 'Press again to delete slot $slot (BACK = cancel)';
				refresh();
				return;
			}
			if (bindSlot(slot))
			{
				staticSave.erase();
				staticSave.flush();
			}
			staticSave.close();
			FlxG.sound.play(Paths.sound('cancel_sound'));
			deleting = false;
			pendingDelete = -1;
			saveStatus = 'Slot $slot deleted';
			refresh();
			return;
		}

		FlxG.sound.play(Paths.sound('confirm_sound'));
		PlayState.saveSlot = slot;
		PlayState.noSave = false;

		if (!slotUsed(slot))
		{
			PlayState.newGame();
			PlayState.saveSlot = slot;
			PlayState.noSave = false;
			startAfterDelay(function() GameState.switchState(new CharacterState()));
			return;
		}

		if (!bindSlot(slot))
		{
			saveStatus = 'Could not open slot $slot';
			refresh();
			return;
		}
		var character:String = staticSave.data.character != null ? Std.string(staticSave.data.character) : CharacterState.selectedCharacter;
		var characterIndex:Int = staticSave.data.characterIndex != null ? Std.int(staticSave.data.characterIndex) : 0;
		var stage:String = Std.string(staticSave.data.stage);
		var act:Int = staticSave.data.act != null ? Std.int(staticSave.data.act) : 1;
		var score:Int = staticSave.data.score != null ? Std.int(staticSave.data.score) : 0;
		var lives:Int = staticSave.data.lives != null ? Std.int(staticSave.data.lives) : 3;
		staticSave.close();

		CharacterState.selectedCharacter = character;
		CharacterState.selectedCharacterIndex = characterIndex;
		PlayState.resumeFrom(stage, act, score, lives);
		PlayState.saveSlot = slot;
		PlayState.noSave = false;

		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		startAfterDelay(function() GameState.switchState(new PlayState()));
	}

	private function refresh():Void
	{
		var output:String = 'SELECT SAVE\n\n';

		for (i in 0...rowCount())
		{
			var prefix:String = i == selected ? '> ' : '';
			var suffix:String = i == selected ? ' <' : '';
			output += prefix + rowLabel(i) + suffix + '\n';
		}

		t.text = output;
		t.screenCenter();
		if (statusText != null) statusText.text = saveStatus;
	}
}
