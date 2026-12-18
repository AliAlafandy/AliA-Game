package mobile.controls;

import flixel.util.FlxSave;

typedef GroupLayout =
{
	var dx:Float;
	var dy:Float;
	var scale:Float;
}

private typedef Base =
{
	var x:Float;
	var y:Float;
	var sx:Float;
	var sy:Float;
}

class MobileLayout
{
	public static final GROUPS:Array<String> = ['dpad', 'jump', 'power', 'pause', 'back'];
	public static final NAMES:Map<String, String> = ['dpad' => 'D-PAD', 'jump' => 'JUMP', 'power' => 'BOOST', 'pause' => 'PAUSE', 'back' => 'BACK'];

	private static var layout:Map<String, GroupLayout> = null;
	private static var bases:Map<TouchButton, Base> = new Map<TouchButton, Base>();

	public static function load():Void
	{
		if (layout != null) return;
		layout = new Map<String, GroupLayout>();
		for (g in GROUPS) layout.set(g, {dx: 0, dy: 0, scale: 1});
		try
		{
			var save = new FlxSave();
			save.bind('mobile_layout_v1', CoolUtil.getSavePath());
			if (save.data.groups != null)
			{
				for (g in GROUPS)
				{
					var stored:Dynamic = Reflect.field(save.data.groups, g);
					if (stored != null)
						layout.set(g, {dx: Std.parseFloat(Std.string(stored.dx)), dy: Std.parseFloat(Std.string(stored.dy)), scale: Math.max(0.4, Math.min(2.5, Std.parseFloat(Std.string(stored.scale))))});
				}
			}
		}
		catch (e:Dynamic) {}
	}

	public static function save():Void
	{
		load();
		try
		{
			var save = new FlxSave();
			save.bind('mobile_layout_v1', CoolUtil.getSavePath());
			var out:Dynamic = {};
			for (g in GROUPS) Reflect.setField(out, g, layout.get(g));
			save.data.groups = out;
			save.flush();
		}
		catch (e:Dynamic) {}
	}

	public static function get(group:String):GroupLayout
	{
		load();
		return layout.get(group);
	}

	public static function reset():Void
	{
		load();
		for (g in GROUPS) layout.set(g, {dx: 0, dy: 0, scale: 1});
	}

	public static function members(pad:CustomDPad, group:String):Array<TouchButton>
	{
		var list:Array<TouchButton> = switch (group)
		{
			case 'dpad': [pad.padBG, pad.dPad, pad.arrows, pad.buttonLeft, pad.buttonDown, pad.buttonUp, pad.buttonRight];
			case 'jump': [pad.jumpBG, pad.jumpPad, pad.jumpButton];
			case 'power': [pad.powerBG, pad.powerPad, pad.powerButton];
			case 'pause': [pad.pausePad, pad.pauseButton];
			case 'back': [pad.backPad, pad.backButton];
			default: [];
		};
		return list.filter(function(b:TouchButton):Bool return b != null);
	}

	public static function apply(pad:CustomDPad):Void
	{
		load();
		for (g in GROUPS) applyGroup(pad, g);
	}

	public static function applyGroup(pad:CustomDPad, group:String):Void
	{
		var list = members(pad, group);
		if (list.length == 0) return;
		var l = layout.get(group);

		var anchorX:Float = Math.POSITIVE_INFINITY;
		var anchorY:Float = Math.POSITIVE_INFINITY;
		for (b in list)
		{
			if (!bases.exists(b)) bases.set(b, {x: b.x, y: b.y, sx: b.scale.x, sy: b.scale.y});
			var base = bases.get(b);
			anchorX = Math.min(anchorX, base.x);
			anchorY = Math.min(anchorY, base.y);
		}

		for (b in list)
		{
			var base = bases.get(b);
			b.scale.set(base.sx * l.scale, base.sy * l.scale);
			b.updateHitbox();
			b.setPosition(anchorX + (base.x - anchorX) * l.scale + l.dx, anchorY + (base.y - anchorY) * l.scale + l.dy);
		}
	}
}