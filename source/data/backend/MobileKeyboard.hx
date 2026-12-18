package data.backend;

import flixel.FlxBasic;
import flixel.FlxG;
import flixel.addons.ui.FlxInputText;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;

class MobileKeyboard
{
	private static var registered:Bool = false;
	private static var timer:Float = 0;
	private static var keyboardUp:Bool = false;

	public static function init():Void
	{
		#if mobile
		if (registered) return;
		registered = true;
		FlxG.signals.postUpdate.add(update);
		FlxG.signals.preStateSwitch.add(function() setKeyboard(false));
		#end
	}

	#if mobile
	private static function update():Void
	{
		timer += FlxG.elapsed;
		if (timer < 0.15) return;
		timer = 0;

		var focused:Bool = hasFocusedInput(FlxG.state);
		if (!focused && FlxG.state != null && FlxG.state.subState != null) focused = hasFocusedInput(FlxG.state.subState);
		if (focused != keyboardUp) setKeyboard(focused);
	}

	private static function setKeyboard(show:Bool):Void
	{
		keyboardUp = show;
		try
		{
			if (FlxG.stage != null && FlxG.stage.window != null) FlxG.stage.window.textInputEnabled = show;
		}
		catch (e:Dynamic) {}
	}

	private static function hasFocusedInput(basic:FlxBasic):Bool
	{
		if (basic == null || !basic.exists) return false;

		if (Std.isOfType(basic, FlxInputText))
			return cast(basic, FlxInputText).hasFocus;

		if (Std.isOfType(basic, FlxTypedGroup))
		{
			var group:FlxTypedGroup<Dynamic> = cast basic;
			for (member in group.members)
				if (member != null && hasFocusedInput(member)) return true;
		}
		else if (Std.isOfType(basic, FlxTypedSpriteGroup))
		{
			var spriteGroup:FlxTypedSpriteGroup<Dynamic> = cast basic;
			for (member in spriteGroup.members)
				if (member != null && hasFocusedInput(member)) return true;
		}
		return false;
	}
	#end
}