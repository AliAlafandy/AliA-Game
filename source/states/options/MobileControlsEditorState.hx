package states.options;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import mobile.controls.CustomDPad;
import mobile.controls.MobileLayout;

class MobileControlsEditorState extends GameState
{
	private var pad:CustomDPad;
	private var selected:String = 'dpad';
	private var outline:Array<FlxSprite> = [];
	private var info:FlxText;
	private var dragging:Bool = false;
	private var lastX:Float = 0;
	private var lastY:Float = 0;
	private var buttons:Array<{bg:FlxSprite, label:FlxText, cb:Void->Void}> = [];

	override public function create():Void
	{
		super.create();
		FlxG.camera.bgColor = 0xFF121A28;

		pad = new CustomDPad('EXITE', 'PLAY');
		pad.add(pad.backPad);
		pad.add(pad.backButton);
		MobileLayout.apply(pad);
		add(pad);

		for (i in 0...4)
		{
			var o = new FlxSprite().makeGraphic(1, 1, 0xFFFFE066);
			o.antialiasing = false;
			add(o);
			outline.push(o);
		}

		info = new FlxText(0, FlxG.height * 0.42, FlxG.width, '', 18);
		info.setFormat(null, 18, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
		add(info);

		var w:Float = 130;
		var y:Float = FlxG.height - 54;
		var x:Float = FlxG.width / 2 - (w * 5 + 4 * 8) / 2;
		makeButton(x, y, w, 'SCALE -', function() scaleGroup(-0.1));
		makeButton(x + (w + 8), y, w, 'SCALE +', function() scaleGroup(0.1));
		makeButton(x + (w + 8) * 2, y, w, 'RESET', function() { MobileLayout.reset(); applyAll(); say('Layout reset'); });
		makeButton(x + (w + 8) * 3, y, w, 'NEXT GROUP', nextGroup);
		makeButton(x + (w + 8) * 4, y, w, 'SAVE', saveAndExit);

		refresh();
	}

	private function makeButton(x:Float, y:Float, w:Float, text:String, cb:Void->Void):Void
	{
		var bg = new FlxSprite(x, y).makeGraphic(Std.int(w), 40, 0xFF2D5A7A);
		var label = new FlxText(x, y + 11, w, text, 14);
		label.setFormat(null, 14, FlxColor.WHITE, CENTER);
		add(bg);
		add(label);
		buttons.push({bg: bg, label: label, cb: cb});
	}

	private function say(text:String):Void
	{
		refresh(text);
	}

	private function applyAll():Void
	{
		MobileLayout.apply(pad);
		refresh();
	}

	private function scaleGroup(d:Float):Void
	{
		var l = MobileLayout.get(selected);
		l.scale = Math.max(0.4, Math.min(2.5, l.scale + d));
		MobileLayout.applyGroup(pad, selected);
		refresh();
	}

	private function nextGroup():Void
	{
		var i = MobileLayout.GROUPS.indexOf(selected);
		selected = MobileLayout.GROUPS[(i + 1) % MobileLayout.GROUPS.length];
		refresh();
	}

	private function saveAndExit():Void
	{
		MobileLayout.save();
		GameState.switchState(new OptionsState());
	}

	private function groupRect(group:String):{x:Float, y:Float, w:Float, h:Float}
	{
		var minX:Float = 1e9, minY:Float = 1e9, maxX:Float = -1e9, maxY:Float = -1e9;
		for (b in MobileLayout.members(pad, group))
		{
			minX = Math.min(minX, b.x);
			minY = Math.min(minY, b.y);
			maxX = Math.max(maxX, b.x + b.width);
			maxY = Math.max(maxY, b.y + b.height);
		}
		return {x: minX, y: minY, w: maxX - minX, h: maxY - minY};
	}

	private function refresh(?message:String):Void
	{
		var l = MobileLayout.get(selected);
		info.text = 'EDIT CONTROLS\nSelected: ' + MobileLayout.NAMES.get(selected) + '   Scale: ' + Std.string(Math.round(l.scale * 100) / 100)
			+ '\nDrag a group to move it  -  tap one to select it' + (message != null ? '\n' + message : '');

		var r = groupRect(selected);
		var t:Float = 3;
		place(outline[0], r.x - t, r.y - t, r.w + 2 * t, t);
		place(outline[1], r.x - t, r.y + r.h, r.w + 2 * t, t);
		place(outline[2], r.x - t, r.y, t, r.h);
		place(outline[3], r.x + r.w, r.y, t, r.h);
	}

	private function place(s:FlxSprite, x:Float, y:Float, w:Float, h:Float):Void
	{
		s.scale.set(w, h);
		s.updateHitbox();
		s.setPosition(x, y);
	}

	private function pickGroup(px:Float, py:Float):String
	{
		var i:Int = MobileLayout.GROUPS.length - 1;
		while (i >= 0)
		{
			var g = MobileLayout.GROUPS[i];
			var r = groupRect(g);
			if (r.w > 0 && px >= r.x && px <= r.x + r.w && py >= r.y && py <= r.y + r.h) return g;
			i--;
		}
		return null;
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);

		var px:Float = FlxG.mouse.screenX;
		var py:Float = FlxG.mouse.screenY;
		var down:Bool = FlxG.mouse.pressed;
		var justDown:Bool = FlxG.mouse.justPressed;
		var justUp:Bool = FlxG.mouse.justReleased;
		#if FLX_TOUCH
		for (t in FlxG.touches.list)
		{
			px = t.screenX;
			py = t.screenY;
			down = t.pressed;
			justDown = t.justPressed;
			justUp = t.justReleased;
			break;
		}
		#end

		if (justDown)
		{
			var hitButton:Bool = false;
			for (b in buttons)
			{
				if (px >= b.bg.x && px <= b.bg.x + b.bg.width && py >= b.bg.y && py <= b.bg.y + b.bg.height)
				{
					b.cb();
					hitButton = true;
					break;
				}
			}
			if (!hitButton)
			{
				var g = pickGroup(px, py);
				if (g != null) { selected = g; dragging = true; refresh(); }
			}
			lastX = px;
			lastY = py;
		}
		else if (down && dragging)
		{
			var l = MobileLayout.get(selected);
			l.dx += px - lastX;
			l.dy += py - lastY;
			lastX = px;
			lastY = py;
			MobileLayout.applyGroup(pad, selected);
			refresh();
		}

		if (justUp) dragging = false;

		if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
			saveAndExit();
	}
}
