package data.controls;

import flixel.FlxG;
import flixel.input.keyboard.FlxKey;
import flixel.util.FlxSave;

class GameKeys
{
	public static final ACTIONS:Array<String> = ['left', 'right', 'up', 'down', 'jump', 'power', 'debug', 'pause'];

	public static final LABELS:Map<String, String> = [
		'left' => 'Move Left',
		'right' => 'Move Right',
		'up' => 'Look Up / Debug Up',
		'down' => 'Crouch / Roll / Debug Down',
		'jump' => 'Jump / Spin Dash',
		'power' => 'Boost / Place Object',
		'debug' => 'Debug Mode',
		'pause' => 'Pause'
	];

	private static var binds:Map<String, Array<FlxKey>> = null;
	private static var loaded:Bool = false;

	public static function defaults():Map<String, Array<FlxKey>>
	{
		return [
			'left' => [LEFT, A],
			'right' => [RIGHT, D],
			'up' => [UP, W],
			'down' => [DOWN, S],
			'jump' => [SPACE, Z],
			'power' => [X, SHIFT],
			'debug' => [TAB, NONE],
			'pause' => [ESCAPE, P]
		];
	}

	public static function load():Void
	{
		if (loaded) return;
		loaded = true;
		binds = defaults();
		try
		{
			var save:FlxSave = new FlxSave();
			save.bind('game_keys_v1', CoolUtil.getSavePath());
			if (save.data.keys != null)
			{
				var stored:Map<String, Array<FlxKey>> = save.data.keys;
				for (action => keys in stored)
					if (binds.exists(action) && keys != null && keys.length >= 2) binds.set(action, keys.copy());
			}
		}
		catch (e:Dynamic) {}
	}

	public static function save():Void
	{
		load();
		try
		{
			var save:FlxSave = new FlxSave();
			save.bind('game_keys_v1', CoolUtil.getSavePath());
			save.data.keys = binds;
			save.flush();
		}
		catch (e:Dynamic) {}
	}

	public static function reset():Void
	{
		load();
		binds = defaults();
		save();
	}

	public static function get(action:String):Array<FlxKey>
	{
		load();
		var keys = binds.get(action);
		return keys == null ? [] : keys;
	}

	public static function set(action:String, slot:Int, key:FlxKey):Void
	{
		load();
		var keys = binds.get(action);
		if (keys == null) return;
		while (keys.length < 2) keys.push(NONE);
		keys[slot] = key;
	}

	private static function valid(action:String):Array<FlxKey>
	{
		return get(action).filter(function(k:FlxKey):Bool return k != NONE);
	}

	public static function pressed(action:String):Bool
	{
		var keys = valid(action);
		return keys.length > 0 && FlxG.keys.anyPressed(keys);
	}

	public static function justPressed(action:String):Bool
	{
		var keys = valid(action);
		return keys.length > 0 && FlxG.keys.anyJustPressed(keys);
	}

	public static function keyName(key:FlxKey):String
	{
		return key == NONE ? '---' : key.toString();
	}
}