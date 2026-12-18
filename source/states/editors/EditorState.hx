package states.editors;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import flixel.tweens.FlxTween;
import flixel.tweens.FlxEase;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.ui.AUIBox;
import flixel.ui.AUIButton;

class EditorState extends GameState
{
	private var options:Array<EditorOption>;
	private var selectedIndex:Int = 0;
	private var descriptions:FlxTypedGroup<FlxText>;
	private var footer:FlxText;
	private var optionButtons:Array<AUIButton> = [];
	private var optionLabels:Array<FlxText> = [];
	private var choosing:Bool = false;
	private var flashOverlay:FlxSprite;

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

	override public function create():Void
	{
		super.create();

		if (FlxG.sound.music == null || !FlxG.sound.music.playing) {
		    FlxG.sound.playMusic(Paths.music('menus/menu'), 1, true);
		} else if (FlxG.sound.music != null || !FlxG.sound.music.playing) {
			FlxG.sound.music.resume();
		}

		FlxG.camera.bgColor = 0xFF101722;

		var background = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, 0xFF101722);
		add(background);
		// Keep the editor header clear of the engine's top-left debug overlay.
		add(new AUIBox(0, 48, FlxG.width, 58, "ALI-A GAME / EDITOR ZONE"));

		var subtitle = new FlxText(22, 118, FlxG.width - 44, "Choose a workspace", 16);
		subtitle.setFormat(null, 16, 0xFF9EADC2, LEFT);
		add(subtitle);

		options = [
			{label:"LEVEL EDITOR", description:"Build scenes, place objects and configure level data.", action:openLevelEditor},
			{label:"CHARACTER / ANIMATION EDITOR", description:"Configure characters and create, preview and time sprite animations.", action:openCharacterEditor},
			{label:"CUTSCENE EDITOR", description:"Build cutscenes from dialogue, backgrounds, sounds and effects.", action:openCutsceneEditor}
		];

		descriptions = new FlxTypedGroup<FlxText>();
		add(descriptions);

		var cardW = FlxG.width - 44;
		var cardH = Std.int(Math.min(82, (FlxG.height - 226) / 4));
		for (i in 0...options.length)
		{
			var y = 154 + i * (cardH + 10);
			var option = options[i];
			var index = i;

			var button = new AUIButton(22, y, cardW, cardH, option.label, function() chooseOption(index));
			button.caption.visible = false;
			optionButtons.push(button);
			add(button);

			var label = new FlxText(40, y + 10, cardW - 36, options[i].label, 17);
			label.setFormat(null, 17, FlxColor.WHITE, LEFT);
			label.color = i == selectedIndex ? FlxColor.YELLOW : FlxColor.WHITE;
			optionLabels.push(label);
			add(label);

			var desc = new FlxText(40, y + 42, cardW - 36, options[i].description, 12);
			desc.setFormat(null, 12, 0xFF9EADC2, LEFT);
			descriptions.add(desc);
		}

		flashOverlay = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.WHITE);
		flashOverlay.alpha = 0;
		add(flashOverlay);

		footer = new FlxText(20, FlxG.height - 32, FlxG.width - 40, "UP / DOWN  SELECT     ENTER  OPEN     BACK  MENU", 12);
		footer.setFormat(null, 12, 0xFF8798AE, CENTER);
		add(footer);

		#if mobile
		addCustomDPad('NONE', 'BACK');
		addCustomDPadCam();
		#end
		refreshSelection();
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);
		if (choosing) return;

		if (controls.GAME_UP_P) moveSelection(-1);
		else if (controls.GAME_DOWN_P) moveSelection(1);

		#if !mobile
		if (FlxG.mouse.justMoved)
		{
			for (i in 0...optionButtons.length)
			{
				var b = optionButtons[i].background;
				if (i != selectedIndex && FlxG.mouse.x >= b.x && FlxG.mouse.x <= b.x + b.width && FlxG.mouse.y >= b.y && FlxG.mouse.y <= b.y + b.height)
				{
					selectedIndex = i;
					FlxG.sound.play(Paths.sound("scroll_sound"));
					refreshSelection();
					break;
				}
			}
		}
		#end

		if (controls.ACCEPT) chooseOption(selectedIndex);
		if (controls.BACK) GameState.switchState(new MenuState());
	}

	private function moveSelection(amount:Int):Void
	{
		selectedIndex = FlxMath.wrap(selectedIndex + amount, 0, options.length - 1);
		FlxG.sound.play(Paths.sound("scroll_sound"));
		refreshSelection();
	}

	private function chooseOption(index:Int):Void
	{
		if (choosing) return;
		choosing = true;
		selectedIndex = index;
		refreshSelection();
		FlxG.sound.play(Paths.sound("confirm_sound"));

		var chosen = optionButtons[index];
		FlxTween.cancelTweensOf(chosen);
		FlxTween.cancelTweensOf(chosen.background);
		chosen.background.color = 0xFF4C8CC0;
		FlxTween.tween(chosen.background, {alpha: 1}, 0.08);
		FlxTween.tween(chosen, {x: chosen.x + 18}, 0.12, {ease: FlxEase.quadOut, type: FlxTweenType.PINGPONG});

		flashOverlay.alpha = 0.25;
		FlxTween.tween(flashOverlay, {alpha: 0}, 0.3);

		for (i in 0...optionButtons.length)
		{
			if (i == index) continue;
			FlxTween.cancelTweensOf(optionButtons[i].background);
			FlxTween.tween(optionButtons[i].background, {alpha: 0.08}, 0.25);
			FlxTween.tween(optionLabels[i], {alpha: 0.12}, 0.25);
			FlxTween.tween(descriptions.members[i], {alpha: 0.08}, 0.25);
		}
		FlxTween.tween(optionLabels[index].scale, {x: 1.08, y: 1.08}, 0.14, {ease: FlxEase.backOut});

		new FlxTimer().start(0.45, function(_:FlxTimer) options[index].action());
	}

	private function refreshSelection():Void
	{
		for (i in 0...optionButtons.length)
		{
			var active = i == selectedIndex;
			optionButtons[i].background.color = active ? 0xFF315A7C : 0xFF202B3A;
			optionButtons[i].background.alpha = active ? 0.65 : 0.28;
			if (optionLabels[i] != null)
			{
				optionLabels[i].color = active ? FlxColor.YELLOW : FlxColor.WHITE;
				FlxTween.cancelTweensOf(optionLabels[i]);
				FlxTween.tween(optionLabels[i], {x: active ? 46 : 40, alpha: active ? 1 : 0.78}, 0.16, {ease: FlxEase.quadOut});
			}
			if (descriptions.members[i] != null)
			{
				descriptions.members[i].color = active ? FlxColor.WHITE : 0xFF9EADC2;
				FlxTween.cancelTweensOf(descriptions.members[i]);
				FlxTween.tween(descriptions.members[i], {x: active ? 46 : 40, alpha: active ? 1 : 0.68}, 0.16, {ease: FlxEase.quadOut});
			}
			FlxTween.cancelTweensOf(optionButtons[i]);
			FlxTween.tween(optionButtons[i], {x: active ? 28 : 22}, 0.16, {ease: FlxEase.quadOut});
			FlxTween.cancelTweensOf(optionButtons[i].background);
			FlxTween.tween(optionButtons[i].background, {alpha: active ? 0.95 : 0.55}, 0.16, {ease: FlxEase.quadOut});
		}
	}

	private function openLevelEditor():Void GameState.switchState(new LevelEditorState());
	private function openCharacterEditor():Void GameState.switchState(new CharacterEditorState());
	private function openCutsceneEditor():Void GameState.switchState(new CutsceneEditorState());
}

typedef EditorOption =
{
	var label:String;
	var description:String;
	var action:Void->Void;
}