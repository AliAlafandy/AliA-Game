package substates.options;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.input.keyboard.FlxKey;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import data.controls.GameKeys;

/**
 * PC key bindings for gameplay (PlayState reads them through GameKeys).
 * UP/DOWN: choose action   LEFT/RIGHT: choose slot   ENTER or click: rebind
 * BACKSPACE/DELETE: clear slot   ESC: cancel / close (saves)
 */
class KeyBindsSubState extends FlxSubState
{
	private var rows:Array<String> = [];
	private var selected:Int = 0;
	private var slot:Int = 0;
	private var listening:Bool = false;
	private var text:FlxText;
	private var help:FlxText;
	private var lineHeight:Float = 30;
	private var top:Float = 90;

	public function new()
	{
		super();
		rows = GameKeys.ACTIONS.copy();
		rows.push('RESET TO DEFAULT');
	}

	override public function create():Void
	{
		super.create();

		var shade = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xE0101722);
		shade.scrollFactor.set();
		add(shade);

		var title = new FlxText(0, 24, FlxG.width, 'CONTROLS (KEYBOARD)', 28);
		title.setFormat(null, 28, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
		add(title);

		text = new FlxText(0, top, FlxG.width, '', 20);
		text.setFormat(null, 20, FlxColor.WHITE, CENTER);
		add(text);

		help = new FlxText(0, FlxG.height - 56, FlxG.width, '', 14);
		help.setFormat(null, 14, 0xFF9EADC2, CENTER);
		add(help);

		refresh();
	}

	private function refresh():Void
	{
		var out:String = '';
		for (i in 0...rows.length)
		{
			if (i == rows.length - 1)
			{
				out += (i == selected ? '> ' : '  ') + rows[i] + (i == selected ? ' <' : '') + '\n';
				continue;
			}
			var action = rows[i];
			var keys = GameKeys.get(action);
			var k1 = GameKeys.keyName(keys.length > 0 ? keys[0] : NONE);
			var k2 = GameKeys.keyName(keys.length > 1 ? keys[1] : NONE);
			if (listening && i == selected)
			{
				if (slot == 0) k1 = '...'; else k2 = '...';
			}
			var s1 = (i == selected && slot == 0) ? '[' + k1 + ']' : ' ' + k1 + ' ';
			var s2 = (i == selected && slot == 1) ? '[' + k2 + ']' : ' ' + k2 + ' ';
			out += (i == selected ? '> ' : '  ') + GameKeys.LABELS.get(action) + ':  ' + s1 + '  ' + s2 + '\n';
		}
		text.text = out;
		help.text = listening
			? 'Press the new key  -  ESC cancels'
			: 'UP/DOWN action   LEFT/RIGHT slot   ENTER rebind   BACKSPACE clear   ESC back';
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);

		if (listening)
		{
			if (FlxG.keys.justPressed.ESCAPE) { listening = false; refresh(); return; }
			var key:FlxKey = FlxG.keys.firstJustPressed();
			if (key != NONE)
			{
				GameKeys.set(rows[selected], slot, key);
				listening = false;
				FlxG.sound.play(Paths.sound('confirm_sound'));
				refresh();
			}
			return;
		}

		if (FlxG.keys.justPressed.UP) { selected = (selected - 1 + rows.length) % rows.length; refresh(); }
		if (FlxG.keys.justPressed.DOWN) { selected = (selected + 1) % rows.length; refresh(); }
		if (FlxG.keys.justPressed.LEFT) { slot = 0; refresh(); }
		if (FlxG.keys.justPressed.RIGHT) { slot = 1; refresh(); }

		if (FlxG.mouse.justPressed)
		{
			var row:Int = Std.int((FlxG.mouse.y - text.y) / (text.height / rows.length));
			if (row >= 0 && row < rows.length)
			{
				if (row == selected) activate(); else { selected = row; refresh(); }
			}
		}

		if (FlxG.keys.justPressed.ENTER) activate();

		if (FlxG.keys.justPressed.BACKSPACE || FlxG.keys.justPressed.DELETE)
		{
			if (selected < rows.length - 1) { GameKeys.set(rows[selected], slot, NONE); refresh(); }
		}

		if (FlxG.keys.justPressed.ESCAPE)
		{
			GameKeys.save();
			FlxG.sound.play(Paths.sound('cancel_sound'));
			close();
		}
	}

	private function activate():Void
	{
		if (selected == rows.length - 1)
		{
			GameKeys.reset();
			FlxG.sound.play(Paths.sound('cancel_sound'));
			refresh();
			return;
		}
		listening = true;
		refresh();
	}
}
