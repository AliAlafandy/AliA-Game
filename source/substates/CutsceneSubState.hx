package substates;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import haxe.Json;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

typedef CutsceneStep =
{
	var type:String; // dialogue | background | music | sound | wait | fade | shake
	var value:String; // dialogue: speaker | background/music/sound: asset key | fade: in/out
	var value2:String; // dialogue: text
	var time:Float; // wait / fade / shake duration in seconds
}

typedef CutsceneData =
{
	var name:String;
	var steps:Array<CutsceneStep>;
}

class CutsceneSubState extends FlxSubState
{
	public static final TYPES:Array<String> = ['dialogue', 'background', 'music', 'sound', 'wait', 'fade', 'shake'];

	public static function folder():String
	{
		return Paths.getSharedPath('cutscenes/');
	}

	public static function load(name:String):CutsceneData
	{
		#if sys
		try
		{
			var path = folder() + name + '.json';
			if (FileSystem.exists(path))
			{
				var data:CutsceneData = Json.parse(File.getContent(path));
				if (data.steps == null) data.steps = [];
				return data;
			}
		}
		catch (e:Dynamic) {}
		#end
		return null;
	}

	public static function list():Array<String>
	{
		var names:Array<String> = [];
		#if sys
		try
		{
			var dir = folder();
			if (FileSystem.exists(dir))
				for (f in FileSystem.readDirectory(dir))
					if (f.toLowerCase().endsWith('.json')) names.push(f.substr(0, f.length - 5));
		}
		catch (e:Dynamic) {}
		#end
		names.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));
		return names;
	}

	private var data:CutsceneData;
	private var onFinish:Void->Void;
	private var index:Int = -1;
	private var waiting:Bool = false;
	private var finished:Bool = false;

	private var bg:FlxSprite;
	private var box:FlxSprite;
	private var speaker:FlxText;
	private var line:FlxText;
	private var fullText:String = '';
	private var typed:Float = 0;
	private var typing:Bool = false;
	private var waitingForInput:Bool = false;

	public function new(data:CutsceneData, ?onFinish:Void->Void)
	{
		super();
		this.data = data;
		this.onFinish = onFinish;
	}

	override public function create():Void
	{
		super.create();
		bg = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		add(bg);

		box = new FlxSprite(0, FlxG.height - 150).makeGraphic(FlxG.width, 150, 0xCC000000);
		box.visible = false;
		add(box);
		speaker = new FlxText(24, FlxG.height - 142, FlxG.width - 48, '', 20);
		speaker.setFormat(null, 20, FlxColor.YELLOW, LEFT, OUTLINE, FlxColor.BLACK);
		add(speaker);
		line = new FlxText(24, FlxG.height - 112, FlxG.width - 48, '', 18);
		line.setFormat(null, 18, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
		add(line);

		next();
	}

	private function finish():Void
	{
		if (finished) return;
		finished = true;
		close();
		if (onFinish != null) onFinish();
	}

	private function next():Void
	{
		if (finished) return;
		index++;
		waiting = false;
		waitingForInput = false;
		if (data == null || data.steps == null || index >= data.steps.length) { finish(); return; }

		var step = data.steps[index];
		var duration:Float = step.time > 0 ? step.time : 0.5;

		switch (step.type)
		{
			case 'dialogue':
				box.visible = true;
				speaker.text = step.value == null ? '' : step.value;
				fullText = step.value2 == null ? '' : step.value2;
				line.text = '';
				typed = 0;
				typing = true;
				waitingForInput = true;
			case 'background':
				try
				{
					var s = new FlxSprite().loadGraphic(Paths.image(step.value));
					s.setGraphicSize(FlxG.width, FlxG.height);
					s.updateHitbox();
					remove(bg, true);
					bg.destroy();
					bg = s;
					insert(0, bg);
				}
				catch (e:Dynamic) {}
				next();
			case 'music':
				try { FlxG.sound.playMusic(Paths.music(step.value), 1, true); } catch (e:Dynamic) {}
				next();
			case 'sound':
				try { FlxG.sound.play(Paths.sound(step.value)); } catch (e:Dynamic) {}
				next();
			case 'fade':
				var fadeIn:Bool = step.value == 'in';
				FlxG.camera.fade(FlxColor.BLACK, duration, fadeIn);
				waitFor(duration);
			case 'shake':
				FlxG.camera.shake(0.01, duration);
				waitFor(duration);
			default: // wait
				waitFor(duration);
		}
	}

	private function waitFor(seconds:Float):Void
	{
		waiting = true;
		new FlxTimer().start(seconds, function(_:FlxTimer) { if (!finished && waiting) next(); });
	}

	private function pressed():Bool
	{
		var p:Bool = FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.SPACE || FlxG.mouse.justPressed;
		#if FLX_TOUCH
		for (t in FlxG.touches.list) if (t.justPressed) p = true;
		#end
		return p;
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);
		if (finished) return;

		if (FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.camera.stopFX();
			finish();
			return;
		}

		if (typing)
		{
			typed += elapsed * 45;
			var shown:Int = Std.int(Math.min(fullText.length, typed));
			line.text = fullText.substr(0, shown);
			if (shown >= fullText.length) typing = false;
		}

		if (waitingForInput && pressed())
		{
			if (typing) { typing = false; line.text = fullText; }
			else next();
		}
	}
}