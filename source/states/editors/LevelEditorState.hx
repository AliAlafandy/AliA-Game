package states.editors;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.group.FlxGroup.FlxTypedGroup;
import openfl.geom.Rectangle;
import data.backend.StageData;
import data.backend.StageData.LevelBin;
import states.PlayState;
import haxe.io.Bytes;
import lime.utils.Resource;

#if sys
import lime.ui.FileDialog;
import lime.system.System;
import sys.FileSystem;
import sys.io.File;
#end

using StringTools;

/**
 * Level editor modelled on the Geometry Dash editor:
 *   BUILD tab  - pick a tool from the palette, tap/click the canvas to place
 *   EDIT tab   - tap an object to select it, drag to move, nudge/resize buttons
 *   DELETE tab - tap an object to delete it
 *   LEVEL tab  - world size, ground, camera, act, level select, next stage
 *
 * Pan: drag with HAND tool / empty space, right or middle mouse, SPACE+drag, arrow keys/WASD.
 * Zoom: mouse wheel, + / - keys, side buttons. Undo/redo: CTRL+Z / CTRL+Y.
 * Save: CTRL+S. Playtest: F5 (saves first, BACKSPACE returns to the editor).
 *
 * <LevelName>.ellawy is act 1, <LevelName>_Act2.ellawy is act 2.
 */
class LevelEditorState extends GameState
{
	private static inline var TOP_H:Int = 44;
	private static inline var PANEL_H:Int = 160;
	private static inline var TAB_H:Int = 30;
	private static inline var SIDE_W:Int = 58;
	private static inline var RING_SIZE:Int = 18;
	private static inline var PLAYER_W:Int = 40;
	private static inline var PLAYER_H:Int = 56;
	private static inline var DRAG_THRESHOLD:Float = 8;

	private static inline var TAB_BUILD:Int = 0;
	private static inline var TAB_EDIT:Int = 1;
	private static inline var TAB_DELETE:Int = 2;
	private static inline var TAB_LEVEL:Int = 3;

	private static inline var TOOL_HAND:Int = 0;
	private static inline var TOOL_SPAWN:Int = 1;
	private static inline var TOOL_RING:Int = 2;
	private static inline var TOOL_RING5:Int = 3;
	private static inline var TOOL_BLOCK:Int = 4;
	private static inline var TOOL_GOAL:Int = 5;
	private static inline var TOOL_BG:Int = 6;

	private static inline var KIND_NONE:Int = -1;
	private static inline var KIND_SPAWN:Int = 0;
	private static inline var KIND_BG:Int = 1;
	private static inline var KIND_RING:Int = 2;
	private static inline var KIND_BLOCK:Int = 3;
	private static inline var KIND_GOAL:Int = 4;

	private static inline var DRAG_NONE:Int = 0;
	private static inline var DRAG_PAN:Int = 1;
	private static inline var DRAG_PLACE:Int = 2;
	private static inline var DRAG_MOVE:Int = 3;
	private static inline var DRAG_SIZE:Int = 4;
	private static inline var DRAG_DELETE:Int = 5;
	private static inline var DRAG_EMPTY:Int = 6;

	// ---- model ----
	private var levelName:String = "NewLevel";
	private var act:Int = 1;
	private var level:LevelBin;
	private var missingActFile:Bool = false;
	private var modified:Bool = false;
	private var discardArmed:Bool = false;
	private var discardTimer:Float = 0;
	private var undoStack:Array<LevelBin> = [];
	private var redoStack:Array<LevelBin> = [];

	// ---- view ----
	private var viewX:Float = 0;
	private var viewY:Float = 0;
	private var zoom:Float = 0.5;
	private var gridSize:Int = 16;
	private var snapOn:Bool = true;
	private var gridOn:Bool = true;
	private var gridDirty:Bool = true;
	private var layoutDirty:Bool = true;

	// ---- ui ----
	private var uiCam:FlxCamera;
	private var panelY:Int = 0;
	private var sideBottom:Int = 0;
	private var buttons:Array<EdButton> = [];
	private var tabButtons:Array<EdButton> = [];
	private var toolButtons:Array<EdButton> = [];
	private var tabPanels:Array<Array<EdButton>> = [[], [], [], []];
	private var snapButton:EdButton;
	private var gridButton:EdButton;
	private var sizeButton:EdButton;
	private var ctrlGroundButton:EdButton;
	private var infoText:FlxText;
	private var titleText:FlxText;
	private var statusText:FlxText;
	private var statusTimer:Float = 0;
	private var contentY:Int = 0;
	private var tab:Int = TAB_BUILD;
	private var tool:Int = TOOL_HAND;
	private var selKind:Int = KIND_NONE;
	private var selIndex:Int = -1;

	// ---- world sprites ----
	private var skyRect:FlxSprite;
	private var underRect:FlxSprite;
	private var groundLine:FlxSprite;
	private var gridSprite:FlxSprite;
	private var bgGroup:FlxTypedGroup<FlxSprite>;
	private var platGroup:FlxTypedGroup<FlxSprite>;
	private var ringGroup:FlxTypedGroup<FlxSprite>;
	private var bgSprites:Array<FlxSprite> = [];
	private var platSprites:Array<FlxSprite> = [];
	private var ringSprites:Array<FlxSprite> = [];
	private var goalSprite:FlxSprite;
	private var spawnSprite:FlxSprite;
	private var outline:Array<FlxSprite> = [];
	private var ghost:FlxSprite;

	// ---- pointer ----
	private var ptrX:Float = 0;
	private var ptrY:Float = 0;
	private var ptrDown:Bool = false;
	private var ptrJustDown:Bool = false;
	private var ptrJustUp:Bool = false;
	private var panHeld:Bool = false;
	private var lastPtrX:Float = 0;
	private var lastPtrY:Float = 0;
	private var dragMode:Int = DRAG_NONE;
	private var dragMoved:Bool = false;
	private var dragStartX:Float = 0;
	private var dragStartY:Float = 0;
	private var dragOffX:Float = 0;
	private var dragOffY:Float = 0;
	private var blockStartX:Float = 0;
	private var blockStartY:Float = 0;
	private var pressedUi:Bool = false;
	private var pickKind:Int = KIND_NONE;
	private var pickIndex:Int = -1;
	private var bndX:Float = 0;
	private var bndY:Float = 0;
	private var bndW:Float = 0;
	private var bndH:Float = 0;

	public function new(?name:String = "NewLevel", ?act:Int = 1, ?unused:Int = 24)
	{
		super();
		levelName = name;
		this.act = act < 1 ? 1 : act;
	}

	override public function create():Void
	{
		super.create();
		StageData.currentAct = act;
		FlxG.camera.bgColor = 0xFF0B111B;
		FlxG.mouse.visible = true;

		uiCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
		uiCam.bgColor = FlxColor.TRANSPARENT;
		FlxG.cameras.add(uiCam, false);

		loadLevelFromDisk();
		buildWorld();
		buildUI();
		fitView();
		rebuildObjects();
		setTool(TOOL_HAND);
		setTab(TAB_BUILD);
		refreshToggles();
	}

	// ------------------------------------------------------------------
	// Loading / template
	// ------------------------------------------------------------------

	private function loadLevelFromDisk():Void
	{
		StageData.currentAct = act;
		missingActFile = act > 1 && !StageData.ellawyFileExists(levelName, StageData.levelFileName(levelName, act));
		level = LevelBin.load(levelName);
		if (level == null) level = newLevelTemplate(levelName);
		undoStack = [];
		redoStack = [];
		modified = false;
	}

	private function newLevelTemplate(name:String):LevelBin
	{
		var l = new LevelBin();
		l.name = name;
		l.stage = name;
		l.groundY = 520;
		l.worldWidth = 3200;
		l.playerX = 160;
		l.playerY = 440;
		l.music = "";
		l.platforms.push({x: 0, y: 520, w: 3200, h: 64});
		l.goalX = 3000;
		l.goalY = -1;
		return l;
	}

	// ------------------------------------------------------------------
	// Construction
	// ------------------------------------------------------------------

	private function makeRect(color:FlxColor):FlxSprite
	{
		var s = new FlxSprite();
		s.makeGraphic(1, 1, FlxColor.WHITE);
		s.color = color;
		s.antialiasing = false;
		add(s);
		return s;
	}

	private function buildWorld():Void
	{
		skyRect = makeRect(0xFF1B2A42);
		underRect = makeRect(0xFF241C18);
		bgGroup = new FlxTypedGroup<FlxSprite>();
		add(bgGroup);
		groundLine = makeRect(0xFF8F9BAE);

		gridSprite = new FlxSprite(0, 0);
		gridSprite.makeGraphic(FlxG.width, FlxG.height, FlxColor.TRANSPARENT, true);
		add(gridSprite);

		platGroup = new FlxTypedGroup<FlxSprite>();
		add(platGroup);
		ringGroup = new FlxTypedGroup<FlxSprite>();
		add(ringGroup);

		goalSprite = makeRect(0xFFE04040);
		spawnSprite = makeRect(0xFF55CCFF);
		for (i in 0...4) outline.push(makeRect(0xFFFFE066));
		ghost = makeRect(0xFF9BE39B);
		ghost.alpha = 0.5;
		ghost.visible = false;
	}

	private function makePanel(x:Float, y:Float, w:Float, h:Float):FlxSprite
	{
		var p = new FlxSprite(x, y);
		p.makeGraphic(Std.int(w), Std.int(h), FlxColor.WHITE);
		p.color = 0xFF161F2E;
		p.alpha = 0.93;
		p.cameras = [uiCam];
		add(p);
		return p;
	}

	private function makeButton(x:Float, y:Float, w:Float, h:Float, text:String, cb:Void->Void, color:FlxColor = 0xFF2B3B55, size:Int = 12):EdButton
	{
		var b = new EdButton(x, y, w, h, text, cb, color, size);
		b.bg.cameras = [uiCam];
		b.label.cameras = [uiCam];
		add(b.bg);
		add(b.label);
		buttons.push(b);
		return b;
	}

	private function makeText(x:Float, y:Float, w:Float, size:Int, color:FlxColor):FlxText
	{
		var t = new FlxText(x, y, Std.int(w), "", size);
		t.setFormat(null, size, color, LEFT);
		t.cameras = [uiCam];
		add(t);
		return t;
	}

	private function buildUI():Void
	{
		var W:Int = FlxG.width;
		var H:Int = FlxG.height;
		panelY = H - PANEL_H;
		sideBottom = TOP_H + 4 + 6 * 46 + 8;

		makePanel(0, 0, W, TOP_H);
		makePanel(0, panelY, W, PANEL_H);
		makePanel(W - SIDE_W, TOP_H + 4, SIDE_W, sideBottom - TOP_H - 4);

		// ---- top bar ----
		makeButton(6, 6, 68, TOP_H - 12, "BACK", leaveEditor, 0xFF5A2D3A);
		titleText = makeText(84, 13, W - 560, 16, FlxColor.WHITE);
		var rx:Float = W - 6;
		rx -= 92; makeButton(rx, 6, 88, TOP_H - 12, "PLAY", playTest, 0xFF2E7D46, 14);
		rx -= 66; makeButton(rx, 6, 62, TOP_H - 12, "REDO", redo);
		rx -= 66; makeButton(rx, 6, 62, TOP_H - 12, "UNDO", undo);
		rx -= 70; makeButton(rx, 6, 66, TOP_H - 12, "LOAD", loadLevel);
		rx -= 70; makeButton(rx, 6, 66, TOP_H - 12, "SAVE", function() saveLevel(), 0xFF2D5A7A);

		// ---- side column ----
		var sx:Float = W - SIDE_W + 4;
		var sy:Float = TOP_H + 8;
		makeButton(sx, sy, SIDE_W - 8, 40, "+", function() zoomAt(1.25, FlxG.width / 2, panelY / 2), 0xFF2B3B55, 20);
		makeButton(sx, sy + 46, SIDE_W - 8, 40, "-", function() zoomAt(0.8, FlxG.width / 2, panelY / 2), 0xFF2B3B55, 20);
		gridButton = makeButton(sx, sy + 92, SIDE_W - 8, 40, "GRID", function() { gridOn = !gridOn; gridDirty = true; refreshToggles(); }, 0xFF2B3B55, 11);
		snapButton = makeButton(sx, sy + 138, SIDE_W - 8, 40, "SNAP", function() { snapOn = !snapOn; refreshToggles(); }, 0xFF2B3B55, 11);
		sizeButton = makeButton(sx, sy + 184, SIDE_W - 8, 40, "G16", cycleGridSize, 0xFF2B3B55, 11);
		makeButton(sx, sy + 230, SIDE_W - 8, 40, "FIT", fitView, 0xFF2B3B55, 12);

		// ---- tabs ----
		var tabNames = ["BUILD", "EDIT", "DELETE", "LEVEL"];
		for (i in 0...4)
		{
			var idx = i;
			tabButtons.push(makeButton(8 + i * 116, panelY + 4, 112, TAB_H - 4, tabNames[i], function() setTab(idx), 0xFF22304A, 13));
		}
		statusText = makeText(8 + 4 * 116 + 8, panelY + 9, W - 500, 12, FlxColor.LIME);

		contentY = panelY + TAB_H + 10;
		infoText = makeText(8, contentY, 300, 13, 0xFFC8D4E6);

		// ---- BUILD palette ----
		var toolNames = ["HAND\n(pan)", "SPAWN", "RING", "RING\nx5", "BLOCK", "GOAL", "BG\nLAYER"];
		var toolW:Int = Std.int((W - 16 - 6 * 6) / 7);
		for (i in 0...7)
		{
			var idx = i;
			var b = makeButton(8 + i * (toolW + 6), contentY, toolW, 54, toolNames[i], function() setTool(idx), 0xFF2B3B55, 13);
			toolButtons.push(b);
			tabPanels[TAB_BUILD].push(b);
		}

		// ---- EDIT grid ----
		var e = TAB_EDIT;
		gridBtn(e, 0, 0, "X -", function() nudge(-1, 0));
		gridBtn(e, 1, 0, "X +", function() nudge(1, 0));
		gridBtn(e, 2, 0, "Y -", function() nudge(0, -1));
		gridBtn(e, 3, 0, "Y +", function() nudge(0, 1));
		gridBtn(e, 4, 0, "DUPLICATE", duplicateSelected, 0xFF2D5A7A);
		gridBtn(e, 5, 0, "DELETE", deleteSelected, 0xFF5A2D3A);
		gridBtn(e, 0, 1, "W -", function() resizeBlock(-2, 0));
		gridBtn(e, 1, 1, "W +", function() resizeBlock(2, 0));
		gridBtn(e, 2, 1, "H -", function() resizeBlock(0, -1));
		gridBtn(e, 3, 1, "H +", function() resizeBlock(0, 1));
		gridBtn(e, 4, 1, "VALUE -", function() changeRingValue(-1));
		gridBtn(e, 5, 1, "VALUE +", function() changeRingValue(1));
		gridBtn(e, 0, 2, "SCALE -", function() scaleLayer(-100));
		gridBtn(e, 1, 2, "SCALE +", function() scaleLayer(100));
		gridBtn(e, 2, 2, "GROUND", toggleLayerGround);
		gridBtn(e, 3, 2, "TILE X", toggleLayerTile);
		gridBtn(e, 4, 2, "IMAGE <", function() cycleBgImage(-1));
		gridBtn(e, 5, 2, "IMAGE >", function() cycleBgImage(1));

		// ---- DELETE ----
		gridBtn(TAB_DELETE, 0, 0, "DELETE\nSELECTED", deleteSelected, 0xFF5A2D3A);
		gridBtn(TAB_DELETE, 1, 0, "CLEAR\nRINGS", clearRings, 0xFF5A2D3A);

		// ---- LEVEL ----
		var l = TAB_LEVEL;
		gridBtn(l, 0, 0, "WIDTH -", function() levelNum(0, -320));
		gridBtn(l, 1, 0, "WIDTH +", function() levelNum(0, 320));
		gridBtn(l, 2, 0, "GROUND -", function() levelNum(1, -16));
		gridBtn(l, 3, 0, "GROUND +", function() levelNum(1, 16));
		gridBtn(l, 4, 0, "FLOOR", buildFloor, 0xFF2D5A7A);
		gridBtn(l, 0, 1, "CAMERA -", function() levelNum(2, -100));
		gridBtn(l, 1, 1, "CAMERA +", function() levelNum(2, 100));
		gridBtn(l, 2, 1, "DEADZONE -", function() levelNum(3, -20));
		gridBtn(l, 3, 1, "DEADZONE +", function() levelNum(3, 20));
		gridBtn(l, 0, 2, "ACT -", function() switchAct(-1));
		gridBtn(l, 1, 2, "ACT +", function() switchAct(1));
		gridBtn(l, 2, 2, "LEVEL <", function() switchLevel(-1));
		gridBtn(l, 3, 2, "LEVEL >", function() switchLevel(1));
		gridBtn(l, 4, 2, "NEW\nLEVEL", newLevel, 0xFF2E7D46);
		gridBtn(l, 5, 2, "NEXT\nSTAGE >", cycleNextStage);
	}

	private function gridBtn(tabIdx:Int, col:Int, row:Int, text:String, cb:Void->Void, color:FlxColor = 0xFF2B3B55):EdButton
	{
		var W:Int = FlxG.width;
		var gridX:Int = Std.int(W * 0.36);
		var cellW:Int = Std.int((W - gridX - 8 - 5 * 4) / 6);
		var b = makeButton(gridX + col * (cellW + 4), contentY + row * 36, cellW, 32, text, cb, color, 11);
		tabPanels[tabIdx].push(b);
		return b;
	}

	// ------------------------------------------------------------------
	// Tabs / tools / status
	// ------------------------------------------------------------------

	private function setTab(i:Int):Void
	{
		tab = i;
		for (j in 0...tabPanels.length)
			for (b in tabPanels[j]) b.visible = (j == tab);
		for (j in 0...tabButtons.length) tabButtons[j].setHighlight(j == tab);
		if (tab == TAB_BUILD)
		{
			infoText.setPosition(8, contentY + 60);
			infoText.fieldWidth = FlxG.width - 20;
		}
		else
		{
			infoText.setPosition(8, contentY);
			infoText.fieldWidth = FlxG.width * 0.34;
		}
		refreshInfo();
	}

	private function setTool(i:Int):Void
	{
		tool = i;
		for (j in 0...toolButtons.length) toolButtons[j].setHighlight(j == tool);
		refreshInfo();
	}

	private function refreshToggles():Void
	{
		gridButton.setText("GRID\n" + (gridOn ? "ON" : "OFF"));
		snapButton.setText("SNAP\n" + (snapOn ? "ON" : "OFF"));
		sizeButton.setText("SIZE\n" + gridSize);
		gridButton.setHighlight(gridOn);
		snapButton.setHighlight(snapOn);
	}

	private function cycleGridSize():Void
	{
		gridSize = gridSize == 8 ? 16 : (gridSize == 16 ? 32 : (gridSize == 32 ? 64 : 8));
		gridDirty = true;
		refreshToggles();
	}

	private function say(text:String):Void
	{
		statusText.text = text;
		statusTimer = 5;
	}

	private function markModified():Void
	{
		modified = true;
		discardArmed = false;
		layoutDirty = true;
		refreshInfo();
	}

	private function confirmDiscard():Bool
	{
		if (!modified || discardArmed) return true;
		discardArmed = true;
		discardTimer = 4;
		say("Unsaved changes! Press again to discard them.");
		return false;
	}

	private function refreshInfo():Void
	{
		if (level == null || infoText == null) return;
		titleText.text = "LEVEL EDITOR / " + levelName + " / ACT " + act + (modified ? " *" : "");

		if (tab == TAB_BUILD)
		{
			var hint = ["Drag to pan the view.", "Tap to set where the player starts.", "Tap to place a ring.", "Tap to place a row of 5 rings.", "Drag to draw a one-way platform (tap = default size).", "Tap to place the goal post that ends the act.", "Tap to add a background layer (pick its image in EDIT)."];
			infoText.text = hint[tool] + "\nRings: " + level.flashes.length + "   Blocks: " + level.platforms.length + "   Layers: " + level.backgrounds.length;
		}
		else if (tab == TAB_EDIT)
		{
			infoText.text = describeSelection();
		}
		else if (tab == TAB_DELETE)
		{
			infoText.text = "Tap an object on the canvas to delete it,\nor select it in EDIT and press DELETE.";
		}
		else
		{
			var next = level.nextStage == "" ? "(auto)" : level.nextStage;
			infoText.text = "Level: " + levelName + "   Act: " + act + "\nFile: " + StageData.levelFileName(levelName, act) + ".ellawy"
				+ (missingActFile ? "  (new - uses Act 1 layout until saved)" : "")
				+ "\nWorld width: " + level.worldWidth + "   Ground Y: " + level.groundY
				+ "\nCamera zoom: " + (level.cameraZoom / 1000) + "   Deadzone: " + level.cameraDeadzoneWidth + "x" + level.cameraDeadzoneHeight
				+ "\nNext stage: " + next;
		}
	}

	private function describeSelection():String
	{
		if (!getBounds(selKind, selIndex)) return "Nothing selected.\nTap an object on the canvas.";
		var name = "";
		var extra = "";
		if (selKind == KIND_SPAWN) name = "Player spawn";
		else if (selKind == KIND_GOAL) name = "Goal post";
		else if (selKind == KIND_RING) { name = "Ring"; extra = "\nValue: " + level.flashes[selIndex].value; }
		else if (selKind == KIND_BLOCK) name = "Platform (one-way)";
		else if (selKind == KIND_BG)
		{
			var b = level.backgrounds[selIndex];
			name = "Background layer";
			extra = "\n" + b.image + "\nScale: " + (b.scaleX / 1000) + "x" + (b.scaleY / 1000) + "   Ground: " + (b.isGround ? "ON" : "OFF") + "   Tile: " + (b.isMultiple ? "ON" : "OFF");
		}
		return name + "\nX: " + Std.int(bndX) + "   Y: " + Std.int(bndY) + "\nW: " + Std.int(bndW) + "   H: " + Std.int(bndH) + extra;
	}

	// ------------------------------------------------------------------
	// Coordinate helpers
	// ------------------------------------------------------------------

	private inline function s2wX(sx:Float):Float return sx / zoom + viewX;
	private inline function s2wY(sy:Float):Float return sy / zoom + viewY;

	private function snapV(v:Float):Float
	{
		return snapOn ? Math.round(v / gridSize) * gridSize : Math.round(v);
	}

	private function spawnTop():Int return level.playerY >= 0 ? level.playerY : level.groundY - PLAYER_H;
	private function goalTop():Int return level.goalY >= 0 ? level.goalY : level.groundY - LevelBin.GOAL_H;

	private function zoomAt(factor:Float, sx:Float, sy:Float):Void
	{
		var wx = s2wX(sx);
		var wy = s2wY(sy);
		zoom = Math.max(0.08, Math.min(3, zoom * factor));
		viewX = wx - sx / zoom;
		viewY = wy - sy / zoom;
		gridDirty = true;
		layoutDirty = true;
	}

	private function fitView():Void
	{
		var availW:Float = FlxG.width - SIDE_W - 20;
		zoom = Math.max(0.1, Math.min(1.0, availW / Math.max(1, level.worldWidth)));
		viewX = -10 / zoom;
		viewY = level.groundY - (panelY * 0.72) / zoom;
		gridDirty = true;
		layoutDirty = true;
	}

	// ------------------------------------------------------------------
	// Rendering
	// ------------------------------------------------------------------

	private function placeRect(spr:FlxSprite, wx:Float, wy:Float, ww:Float, wh:Float):Void
	{
		var x0:Float = (wx - viewX) * zoom;
		var y0:Float = (wy - viewY) * zoom;
		var x1:Float = x0 + ww * zoom;
		var y1:Float = y0 + wh * zoom;
		var sw:Float = FlxG.width;
		var sh:Float = FlxG.height;
		if (x1 <= 0 || y1 <= 0 || x0 >= sw || y0 >= sh)
		{
			spr.visible = false;
			return;
		}
		x0 = Math.max(x0, 0);
		y0 = Math.max(y0, 0);
		x1 = Math.min(x1, sw);
		y1 = Math.min(y1, sh);
		spr.visible = true;
		spr.scale.set(Math.max(1, x1 - x0), Math.max(1, y1 - y0));
		spr.updateHitbox();
		spr.setPosition(x0, y0);
	}

	private function redrawGrid():Void
	{
		var bd = gridSprite.pixels;
		bd.fillRect(bd.rect, 0x00000000);
		if (gridOn)
		{
			var step:Float = gridSize;
			while (step * zoom < 12) step *= 2;
			var rect = new Rectangle(0, 0, 1, 1);
			var wx:Float = Math.floor(viewX / step) * step;
			while ((wx - viewX) * zoom < FlxG.width)
			{
				var px:Int = Std.int((wx - viewX) * zoom);
				if (px >= 0)
				{
					rect.setTo(px, 0, 1, FlxG.height);
					bd.fillRect(rect, (Std.int(wx / step) % 4 == 0) ? 0x33FFFFFF : 0x16FFFFFF);
				}
				wx += step;
			}
			var wy:Float = Math.floor(viewY / step) * step;
			while ((wy - viewY) * zoom < FlxG.height)
			{
				var py:Int = Std.int((wy - viewY) * zoom);
				if (py >= 0)
				{
					rect.setTo(0, py, FlxG.width, 1);
					bd.fillRect(rect, (Std.int(wy / step) % 4 == 0) ? 0x33FFFFFF : 0x16FFFFFF);
				}
				wy += step;
			}
		}
		gridSprite.dirty = true;
	}

	private function layoutWorld():Void
	{
		if (level == null) return;
		var W:Float = FlxG.width;
		var H:Float = FlxG.height;
		var ww:Float = level.worldWidth;
		var gy:Float = level.groundY;

		placeRect(skyRect, 0, -30000, ww, 30000 + gy);
		placeRect(underRect, 0, gy, ww, 30000);
		placeRect(groundLine, 0, gy, ww, Math.max(3, 2 / zoom));

		for (i in 0...bgSprites.length)
		{
			if (i >= level.backgrounds.length) break;
			var b = level.backgrounds[i];
			var s = bgSprites[i];
			s.scale.set(zoom * b.scaleX / 1000, zoom * b.scaleY / 1000);
			s.updateHitbox();
			s.setPosition((b.x - viewX) * zoom, (b.y - viewY) * zoom);
			s.alpha = (selKind == KIND_BG && selIndex == i) ? 0.95 : 0.55;
			s.visible = s.x < W && s.y < H && s.x + s.width > 0 && s.y + s.height > 0;
		}
		for (i in 0...platSprites.length)
		{
			if (i >= level.platforms.length) break;
			var p = level.platforms[i];
			placeRect(platSprites[i], p.x, p.y, p.w, p.h);
		}
		for (i in 0...ringSprites.length)
		{
			if (i >= level.flashes.length) break;
			var r = level.flashes[i];
			placeRect(ringSprites[i], r.x, r.y, RING_SIZE, RING_SIZE);
		}

		if (level.goalX >= 0) placeRect(goalSprite, level.goalX, goalTop(), LevelBin.GOAL_W, LevelBin.GOAL_H);
		else goalSprite.visible = false;
		placeRect(spawnSprite, level.playerX, spawnTop(), PLAYER_W, PLAYER_H);

		if (getBounds(selKind, selIndex))
		{
			var t:Float = 2 / zoom;
			placeRect(outline[0], bndX - t, bndY - t, bndW + 2 * t, t);
			placeRect(outline[1], bndX - t, bndY + bndH, bndW + 2 * t, t);
			placeRect(outline[2], bndX - t, bndY, t, bndH);
			placeRect(outline[3], bndX + bndW, bndY, t, bndH);
		}
		else
			for (o in outline) o.visible = false;
	}

	private function clearGroup(g:FlxTypedGroup<FlxSprite>):Void
	{
		for (m in g.members) if (m != null) m.destroy();
		g.clear();
	}

	/** Recreates sprites only when objects are added/removed or images change. */
	private function rebuildObjects():Void
	{
		clearGroup(bgGroup);
		clearGroup(platGroup);
		clearGroup(ringGroup);
		bgSprites = [];
		platSprites = [];
		ringSprites = [];

		for (b in level.backgrounds)
		{
			var s = new FlxSprite();
			try
			{
				var key = b.image;
				if (key.toLowerCase().endsWith(".png")) key = key.substr(0, key.length - 4);
				s.loadGraphic(Paths.image(key));
			}
			catch (e:Dynamic) {}
			if (s.frames == null || s.frameWidth < 2) s.makeGraphic(160, 90, 0xFF704050);
			bgGroup.add(s);
			bgSprites.push(s);
		}
		for (p in level.platforms)
		{
			var s = new FlxSprite();
			s.makeGraphic(1, 1, FlxColor.WHITE);
			s.color = 0xFF3E8E41;
			s.antialiasing = false;
			platGroup.add(s);
			platSprites.push(s);
		}
		for (r in level.flashes)
		{
			var s = new FlxSprite();
			s.makeGraphic(1, 1, FlxColor.WHITE);
			s.color = 0xFFFFD700;
			s.antialiasing = false;
			ringGroup.add(s);
			ringSprites.push(s);
		}
		layoutDirty = true;
	}

	// ------------------------------------------------------------------
	// Objects: bounds, picking, selection
	// ------------------------------------------------------------------

	private function getBounds(kind:Int, idx:Int):Bool
	{
		if (level == null) return false;
		if (kind == KIND_SPAWN) { bndX = level.playerX; bndY = spawnTop(); bndW = PLAYER_W; bndH = PLAYER_H; return true; }
		if (kind == KIND_GOAL && level.goalX >= 0) { bndX = level.goalX; bndY = goalTop(); bndW = LevelBin.GOAL_W; bndH = LevelBin.GOAL_H; return true; }
		if (kind == KIND_RING && idx >= 0 && idx < level.flashes.length)
		{
			var r = level.flashes[idx];
			bndX = r.x; bndY = r.y; bndW = RING_SIZE; bndH = RING_SIZE;
			return true;
		}
		if (kind == KIND_BLOCK && idx >= 0 && idx < level.platforms.length)
		{
			var p = level.platforms[idx];
			bndX = p.x; bndY = p.y; bndW = p.w; bndH = p.h;
			return true;
		}
		if (kind == KIND_BG && idx >= 0 && idx < level.backgrounds.length && idx < bgSprites.length)
		{
			var b = level.backgrounds[idx];
			var s = bgSprites[idx];
			bndX = b.x; bndY = b.y;
			bndW = s.frameWidth * b.scaleX / 1000;
			bndH = s.frameHeight * b.scaleY / 1000;
			return true;
		}
		return false;
	}

	private function hitRect(px:Float, py:Float, x:Float, y:Float, w:Float, h:Float, pad:Float):Bool
	{
		return px >= x - pad && px <= x + w + pad && py >= y - pad && py <= y + h + pad;
	}

	private function pickAt(wx:Float, wy:Float):Bool
	{
		pickKind = KIND_NONE;
		pickIndex = -1;
		var pad:Float = 6 / zoom;
		for (i in 0...level.flashes.length)
		{
			var r = level.flashes[i];
			if (hitRect(wx, wy, r.x, r.y, RING_SIZE, RING_SIZE, pad)) { pickKind = KIND_RING; pickIndex = i; return true; }
		}
		if (level.goalX >= 0 && hitRect(wx, wy, level.goalX, goalTop(), LevelBin.GOAL_W, LevelBin.GOAL_H, pad)) { pickKind = KIND_GOAL; pickIndex = 0; return true; }
		if (hitRect(wx, wy, level.playerX, spawnTop(), PLAYER_W, PLAYER_H, pad)) { pickKind = KIND_SPAWN; pickIndex = 0; return true; }
		var i:Int = level.platforms.length - 1;
		while (i >= 0)
		{
			var p = level.platforms[i];
			if (hitRect(wx, wy, p.x, p.y, p.w, p.h, 0)) { pickKind = KIND_BLOCK; pickIndex = i; return true; }
			i--;
		}
		i = level.backgrounds.length - 1;
		while (i >= 0)
		{
			if (getBounds(KIND_BG, i) && hitRect(wx, wy, bndX, bndY, bndW, bndH, 0)) { pickKind = KIND_BG; pickIndex = i; return true; }
			i--;
		}
		return false;
	}

	private function select(kind:Int, idx:Int):Void
	{
		selKind = kind;
		selIndex = idx;
		layoutDirty = true;
		refreshInfo();
	}

	// ------------------------------------------------------------------
	// Undo / redo
	// ------------------------------------------------------------------

	private function pushUndo():Void
	{
		undoStack.push(level.clone());
		if (undoStack.length > 60) undoStack.shift();
		redoStack = [];
		modified = true;
		discardArmed = false;
	}

	private function afterModelReplace():Void
	{
		if (!getBounds(selKind, selIndex)) { selKind = KIND_NONE; selIndex = -1; }
		rebuildObjects();
		modified = true;
		refreshInfo();
	}

	private function undo():Void
	{
		if (undoStack.length == 0) { say("Nothing to undo."); return; }
		redoStack.push(level.clone());
		level = undoStack.pop();
		afterModelReplace();
	}

	private function redo():Void
	{
		if (redoStack.length == 0) { say("Nothing to redo."); return; }
		undoStack.push(level.clone());
		level = redoStack.pop();
		afterModelReplace();
	}

	// ------------------------------------------------------------------
	// Editing actions
	// ------------------------------------------------------------------

	private function placeObject(wx:Float, wy:Float):Void
	{
		pushUndo();
		if (tool == TOOL_SPAWN)
		{
			level.playerX = Std.int(snapV(wx - PLAYER_W / 2));
			level.playerY = Std.int(snapV(wy - PLAYER_H / 2));
			select(KIND_SPAWN, 0);
		}
		else if (tool == TOOL_RING)
		{
			level.flashes.push({x: Std.int(snapV(wx - RING_SIZE / 2)), y: Std.int(snapV(wy - RING_SIZE / 2)), value: 1});
			rebuildObjects();
			select(KIND_RING, level.flashes.length - 1);
		}
		else if (tool == TOOL_RING5)
		{
			var x0:Float = snapV(wx - RING_SIZE / 2) - 72;
			var y0:Int = Std.int(snapV(wy - RING_SIZE / 2));
			for (i in 0...5) level.flashes.push({x: Std.int(x0 + i * 36), y: y0, value: 1});
			rebuildObjects();
			select(KIND_RING, level.flashes.length - 1);
		}
		else if (tool == TOOL_GOAL)
		{
			level.goalX = Std.int(snapV(wx - LevelBin.GOAL_W / 2));
			level.goalY = Std.int(snapV(wy - LevelBin.GOAL_H / 2));
			select(KIND_GOAL, 0);
		}
		else if (tool == TOOL_BG)
		{
			level.backgrounds.push({image: "levels/" + levelName + "/background", x: Std.int(snapV(wx)), y: Std.int(snapV(wy)), scrollX: 1000, scrollY: 1000, scaleX: 1000, scaleY: 1000, isGround: false, isMultiple: false, multipleCount: 0});
			rebuildObjects();
			select(KIND_BG, level.backgrounds.length - 1);
		}
		markModified();
	}

	private function finishBlock(wx:Float, wy:Float):Void
	{
		var x1:Float = snapV(wx);
		var y1:Float = snapV(wy);
		var x:Float = Math.min(blockStartX, x1);
		var y:Float = Math.min(blockStartY, y1);
		var w:Float = Math.abs(x1 - blockStartX);
		var h:Float = Math.abs(y1 - blockStartY);
		if (!dragMoved || w < gridSize || h < gridSize)
		{
			w = 192;
			h = 32;
			x = snapV(blockStartX - 96);
			y = snapV(blockStartY - 16);
		}
		pushUndo();
		level.platforms.push({x: Std.int(x), y: Std.int(y), w: Std.int(w), h: Std.int(h)});
		rebuildObjects();
		select(KIND_BLOCK, level.platforms.length - 1);
		markModified();
	}

	private function moveSelectedTo(wx:Float, wy:Float):Void
	{
		var x:Int = Std.int(snapV(wx));
		var y:Int = Std.int(snapV(wy));
		if (selKind == KIND_SPAWN) { level.playerX = x; level.playerY = y; }
		else if (selKind == KIND_GOAL) { level.goalX = x; level.goalY = y; }
		else if (selKind == KIND_RING && selIndex < level.flashes.length) { level.flashes[selIndex].x = x; level.flashes[selIndex].y = y; }
		else if (selKind == KIND_BLOCK && selIndex < level.platforms.length) { level.platforms[selIndex].x = x; level.platforms[selIndex].y = y; }
		else if (selKind == KIND_BG && selIndex < level.backgrounds.length) { level.backgrounds[selIndex].x = x; level.backgrounds[selIndex].y = y; }
		markModified();
	}

	private function nudge(sx:Int, sy:Int):Void
	{
		if (!getBounds(selKind, selIndex)) { say("Select an object first (tap it in EDIT)."); return; }
		pushUndo();
		moveSelectedTo(bndX + sx * gridSize, bndY + sy * gridSize);
		// moveSelectedTo snaps; keep exact grid steps even with snap off
		if (!snapOn) { }
	}

	private function resizeBlock(dw:Int, dh:Int):Void
	{
		if (selKind != KIND_BLOCK || selIndex < 0 || selIndex >= level.platforms.length) { say("Select a platform to resize it."); return; }
		pushUndo();
		var p = level.platforms[selIndex];
		p.w = Std.int(Math.max(gridSize, p.w + dw * gridSize));
		p.h = Std.int(Math.max(gridSize, p.h + dh * gridSize));
		markModified();
	}

	private function changeRingValue(d:Int):Void
	{
		if (selKind != KIND_RING || selIndex < 0 || selIndex >= level.flashes.length) { say("Select a ring to change its value."); return; }
		pushUndo();
		level.flashes[selIndex].value = Std.int(Math.max(1, level.flashes[selIndex].value + d));
		markModified();
	}

	private function scaleLayer(amount:Int):Void
	{
		if (selKind != KIND_BG || selIndex < 0 || selIndex >= level.backgrounds.length) { say("Select a background layer to scale it."); return; }
		pushUndo();
		var b = level.backgrounds[selIndex];
		b.scaleX = Std.int(Math.max(100, Math.min(5000, b.scaleX + amount)));
		b.scaleY = Std.int(Math.max(100, Math.min(5000, b.scaleY + amount)));
		markModified();
	}

	private function toggleLayerGround():Void
	{
		if (selKind != KIND_BG || selIndex < 0 || selIndex >= level.backgrounds.length) { say("Select a background layer first."); return; }
		pushUndo();
		var b = level.backgrounds[selIndex];
		b.isGround = !b.isGround;
		if (b.isGround) for (i in 0...level.backgrounds.length) if (i != selIndex) level.backgrounds[i].isGround = false;
		markModified();
		say(b.isGround ? "This layer is now the level's ground collider." : "Ground collider disabled.");
	}

	private function toggleLayerTile():Void
	{
		if (selKind != KIND_BG || selIndex < 0 || selIndex >= level.backgrounds.length) { say("Select a background layer first."); return; }
		pushUndo();
		var b = level.backgrounds[selIndex];
		b.isMultiple = !b.isMultiple;
		markModified();
	}

	private function listLevelImages():Array<String>
	{
		var result:Array<String> = [];
		#if sys
		try
		{
			var dirs:Array<String> = [Paths.getSharedPath("levels/" + levelName)];
			#if MODS_ALLOWED
			dirs.push(Paths.modFolders("levels/" + levelName));
			#end
			for (d in dirs)
			{
				if (!FileSystem.exists(d) || !FileSystem.isDirectory(d)) continue;
				for (f in FileSystem.readDirectory(d))
				{
					if (!f.toLowerCase().endsWith(".png")) continue;
					var key = "levels/" + levelName + "/" + f.substr(0, f.length - 4);
					if (result.indexOf(key) < 0) result.push(key);
				}
			}
		}
		catch (e:Dynamic) {}
		#end
		result.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));
		return result;
	}

	private function cycleBgImage(dir:Int):Void
	{
		if (selKind != KIND_BG || selIndex < 0 || selIndex >= level.backgrounds.length) { say("Select a background layer first."); return; }
		var images = listLevelImages();
		if (images.length == 0) { say("No PNG files found in levels/" + levelName); return; }
		var layer = level.backgrounds[selIndex];
		var idx = images.indexOf(layer.image);
		idx = idx < 0 ? (dir > 0 ? 0 : images.length - 1) : (idx + dir + images.length) % images.length;
		pushUndo();
		layer.image = images[idx];
		rebuildObjects();
		markModified();
	}

	private function duplicateSelected():Void
	{
		if (selKind == KIND_RING && selIndex >= 0 && selIndex < level.flashes.length)
		{
			pushUndo();
			var r = level.flashes[selIndex];
			level.flashes.push({x: r.x + 36, y: r.y, value: r.value});
			rebuildObjects();
			select(KIND_RING, level.flashes.length - 1);
		}
		else if (selKind == KIND_BLOCK && selIndex >= 0 && selIndex < level.platforms.length)
		{
			pushUndo();
			var p = level.platforms[selIndex];
			level.platforms.push({x: p.x + p.w, y: p.y, w: p.w, h: p.h});
			rebuildObjects();
			select(KIND_BLOCK, level.platforms.length - 1);
		}
		else if (selKind == KIND_BG && selIndex >= 0 && selIndex < level.backgrounds.length)
		{
			pushUndo();
			var b = level.backgrounds[selIndex];
			level.backgrounds.push({image: b.image, x: b.x + 64, y: b.y, scrollX: b.scrollX, scrollY: b.scrollY, scaleX: b.scaleX, scaleY: b.scaleY, isGround: false, isMultiple: b.isMultiple, multipleCount: b.multipleCount});
			rebuildObjects();
			select(KIND_BG, level.backgrounds.length - 1);
		}
		else { say("Select a ring, platform or layer to duplicate."); return; }
		markModified();
	}

	private function deleteSelected():Void
	{
		if (selKind == KIND_NONE) { say("Nothing selected."); return; }
		if (selKind == KIND_SPAWN) { say("The spawn point can't be deleted - move it instead."); return; }
		pushUndo();
		if (selKind == KIND_BG && selIndex < level.backgrounds.length) level.backgrounds.splice(selIndex, 1);
		else if (selKind == KIND_RING && selIndex < level.flashes.length) level.flashes.splice(selIndex, 1);
		else if (selKind == KIND_BLOCK && selIndex < level.platforms.length) level.platforms.splice(selIndex, 1);
		else if (selKind == KIND_GOAL) { level.goalX = -1; level.goalY = -1; }
		selKind = KIND_NONE;
		selIndex = -1;
		rebuildObjects();
		markModified();
	}

	private function clearRings():Void
	{
		if (level.flashes.length == 0) { say("No rings to clear."); return; }
		pushUndo();
		level.flashes = [];
		if (selKind == KIND_RING) { selKind = KIND_NONE; selIndex = -1; }
		rebuildObjects();
		markModified();
	}

	private function levelNum(which:Int, d:Int):Void
	{
		pushUndo();
		if (which == 0) level.worldWidth = Std.int(Math.max(640, level.worldWidth + d));
		else if (which == 1) level.groundY = Std.int(Math.max(0, level.groundY + d));
		else if (which == 2) level.cameraZoom = Std.int(Math.max(100, level.cameraZoom + d));
		else
		{
			level.cameraDeadzoneWidth = Std.int(Math.max(40, level.cameraDeadzoneWidth + d));
			level.cameraDeadzoneHeight = Std.int(Math.max(40, level.cameraDeadzoneHeight + d));
		}
		markModified();
	}

	/** Adds (or stretches) a full-width solid floor at the ground line. */
	private function buildFloor():Void
	{
		pushUndo();
		for (p in level.platforms)
		{
			if (p.x <= 0 && p.y == level.groundY)
			{
				p.x = 0;
				p.w = level.worldWidth;
				markModified();
				say("Floor stretched to the world width.");
				return;
			}
		}
		level.platforms.push({x: 0, y: level.groundY, w: level.worldWidth, h: 64});
		rebuildObjects();
		markModified();
		say("Floor added at the ground line.");
	}

	private function cycleNextStage():Void
	{
		var options:Array<String> = [""];
		for (n in StageData.listLevels()) if (n != levelName) options.push(n);
		var idx = options.indexOf(level.nextStage);
		idx = (idx + 1) % options.length;
		pushUndo();
		level.nextStage = options[idx];
		markModified();
	}

	// ------------------------------------------------------------------
	// Level / act switching
	// ------------------------------------------------------------------

	private function switchAct(d:Int):Void
	{
		var a = act + d;
		if (a < 1 || a > PlayState.MAX_ACTS) { say("Acts go from 1 to " + PlayState.MAX_ACTS + "."); return; }
		if (!confirmDiscard()) return;
		FlxG.switchState(new LevelEditorState(levelName, a));
	}

	private function switchLevel(dir:Int):Void
	{
		var names = StageData.listLevels();
		if (names.length == 0) return;
		if (!confirmDiscard()) return;
		var idx = names.indexOf(levelName);
		idx = idx < 0 ? 0 : (idx + dir + names.length) % names.length;
		FlxG.switchState(new LevelEditorState(names[idx], 1));
	}

	private function newLevel():Void
	{
		if (!confirmDiscard()) return;
		var names = StageData.listLevels();
		var n = 1;
		while (names.indexOf("Level" + n) >= 0) n++;
		FlxG.switchState(new LevelEditorState("Level" + n, 1));
	}

	private function leaveEditor():Void
	{
		if (!confirmDiscard()) return;
		StageData.currentAct = 1;
		GameState.switchState(new EditorState());
	}

	// ------------------------------------------------------------------
	// Save / load / playtest
	// ------------------------------------------------------------------

	private function quoteEllawy(value:String):String
	{
		return haxe.Json.stringify(value == null ? "" : value);
	}

	private function buildEllawySource():String
	{
		var out = new StringBuf();
		out.add("local level = {\n");
		out.add("  name: " + quoteEllawy(level.name) + ",\n");
		out.add("  stage: " + quoteEllawy(level.stage) + ",\n");
		out.add("  worldWidth: " + level.worldWidth + ",\n");
		out.add("  groundY: " + level.groundY + ",\n");
		out.add("  music: " + quoteEllawy(level.music) + ",\n");
		out.add("  cameraZoom: " + level.cameraZoom + ",\n");
		out.add("  cameraDeadzoneWidth: " + level.cameraDeadzoneWidth + ",\n");
		out.add("  cameraDeadzoneHeight: " + level.cameraDeadzoneHeight + ",\n");
		out.add("  nextStage: " + quoteEllawy(level.nextStage) + ",\n");
		out.add("  player: { x: " + level.playerX + ", y: " + level.playerY + " },\n");
		if (level.goalX >= 0) out.add("  goal: { x: " + level.goalX + ", y: " + level.goalY + " },\n");
		out.add("  backgrounds: [\n");
		for (i in 0...level.backgrounds.length)
		{
			var item = level.backgrounds[i];
			out.add("    { image: " + quoteEllawy(item.image) + ", x: " + item.x + ", y: " + item.y + ", scrollX: " + item.scrollX + ", scrollY: " + item.scrollY + ", scaleX: " + item.scaleX + ", scaleY: " + item.scaleY + ", isGround: " + (item.isGround ? "true" : "false") + ", isMultiple: " + (item.isMultiple ? "true" : "false") + ", multipleCount: " + item.multipleCount + " }");
			out.add(i + 1 < level.backgrounds.length ? ",\n" : "\n");
		}
		out.add("  ],\n  platforms: [\n");
		for (i in 0...level.platforms.length)
		{
			var p = level.platforms[i];
			out.add("    { x: " + p.x + ", y: " + p.y + ", w: " + p.w + ", h: " + p.h + " }");
			out.add(i + 1 < level.platforms.length ? ",\n" : "\n");
		}
		out.add("  ],\n  items: [\n");
		for (i in 0...level.flashes.length)
		{
			var item = level.flashes[i];
			out.add("    { x: " + item.x + ", y: " + item.y + ", value: " + item.value + " }");
			out.add(i + 1 < level.flashes.length ? ",\n" : "\n");
		}
		out.add("  ]\n}\n");
		return out.toString();
	}

	#if sys
	private function ensureDirectory(dir:String):Void
	{
		if (dir == null || dir == "" || FileSystem.exists(dir)) return;
		ensureDirectory(haxe.io.Path.directory(dir));
		try FileSystem.createDirectory(dir) catch (e:Dynamic) {}
	}
	#end

	private function saveLevel():Bool
	{
	    var source = buildEllawySource();
	    var fileName = StageData.levelFileName(levelName, act) + ".ellawy";
	    #if sys
	    var dialog = new FileDialog();
	    dialog.onSave.add(function(path:String) {
	        if (path != null)
	        {
	            try
	            {
	                ensureDirectory(haxe.io.Path.directory(path));
	                File.saveContent(path, source);
	                modified = false;
	                missingActFile = false;
	                say("Saved: " + path);
	                refreshInfo();
	            }
	            catch (e:Dynamic) say("Save failed: " + Std.string(e));
	        }
	        else say("Save cancelled.");
	    });
	    dialog.onCancel.add(function() say("Save cancelled."));
	    var filter:String = "*.ellawy";
	    dialog.save(Bytes.ofString(source), filter, fileName, "Save Level");
	    return true;
	    #else
	    try
	    {
	        var outputPath = StageData.getLevelAssetPath(levelName, act, fileName);
	        ensureDirectory(haxe.io.Path.directory(outputPath));
	        File.saveContent(outputPath, source);
	        modified = false;
	        missingActFile = false;
	        say("Saved: " + outputPath);
	        refreshInfo();
	        return true;
	    }
	    catch (e:Dynamic)
	    {
	        say("Save failed: " + Std.string(e));
	        return false;
	    }
	    #end
	}

	private function loadLevel():Void
	{
	    if (!confirmDiscard()) return;
	    #if sys
	    var dialog = new FileDialog();
	    dialog.onOpen.add(function(bytes:Bytes) {
	        var content = bytes.toString();
	        var loaded = StageData.parseEllawyLevel(levelName, content);
	        if (loaded != null)
	        {
	            level = loaded;
	            selKind = KIND_NONE;
	            selIndex = -1;
	            undoStack = [];
	            redoStack = [];
	            rebuildObjects();
	            modified = false;
	            refreshInfo();
	            say("Level loaded from file.");
	        }
	        else say("Invalid .ellawy level file.");
	    });
	    dialog.onCancel.add(function() say("Load cancelled."));
	    var filter:String = "*.ellawy";
	    dialog.open(filter, null, "Load Ellawy Level");
	    #else
	    StageData.currentAct = act;
	    var loaded = LevelBin.load(levelName);
	    if (loaded == null) { say("Could not load level " + levelName + " (act " + act + ")."); return; }
	    level = loaded;
	    selKind = KIND_NONE;
	    selIndex = -1;
	    undoStack = [];
	    redoStack = [];
	    rebuildObjects();
	    modified = false;
	    refreshInfo();
	    say("Level reloaded from disk.");
	    #end
	}

	private function playTest():Void
	{
		#if ios
		say("Playtest isn't available on iOS (it needs a direct save).");
		#else
		if (!saveLevel()) return;
		PlayState.curStage = levelName;
		StageData.currentAct = act;
		PlayState.fromEditor = true;
		GameState.switchState(new PlayState());
		#end
	}

	// ------------------------------------------------------------------
	// Input
	// ------------------------------------------------------------------

	private function overUi(x:Float, y:Float):Bool
	{
		return y < TOP_H || y >= panelY || (x >= FlxG.width - SIDE_W && y >= TOP_H + 4 && y < sideBottom);
	}

	private function readPointer():Void
	{
		var usedTouch:Bool = false;
		ptrJustDown = false;
		ptrJustUp = false;
		ptrDown = false;
		#if FLX_TOUCH
		for (t in FlxG.touches.list)
		{
			ptrX = t.screenX;
			ptrY = t.screenY;
			ptrDown = t.pressed;
			ptrJustDown = t.justPressed;
			ptrJustUp = t.justReleased;
			usedTouch = true;
			break;
		}
		#end
		if (!usedTouch)
		{
			ptrX = FlxG.mouse.screenX;
			ptrY = FlxG.mouse.screenY;
			ptrDown = FlxG.mouse.pressed;
			ptrJustDown = FlxG.mouse.justPressed;
			ptrJustUp = FlxG.mouse.justReleased;
		}
		panHeld = FlxG.keys.pressed.SPACE;
		#if FLX_MOUSE_ADVANCED
		if (!usedTouch)
		{
			ptrJustDown = ptrJustDown || FlxG.mouse.justPressedMiddle || FlxG.mouse.justPressedRight;
			ptrDown = ptrDown || FlxG.mouse.pressedMiddle || FlxG.mouse.pressedRight;
			ptrJustUp = ptrJustUp || FlxG.mouse.justReleasedMiddle || FlxG.mouse.justReleasedRight;
			panHeld = panHeld || FlxG.mouse.pressedMiddle || FlxG.mouse.pressedRight;
		}
		#end
	}

	private function handleKeys(elapsed:Float):Void
	{
	    if (controls.BACK) { leaveEditor(); return; }
	    var ctrl:Bool = FlxG.keys.pressed.CONTROL;
	
	    if (ctrl)
	    {
	        if (FlxG.keys.justPressed.S) saveLevel();
	        if (FlxG.keys.justPressed.Z) { if (FlxG.keys.pressed.SHIFT) redo(); else undo(); }
	        if (FlxG.keys.justPressed.Y) redo();
	    }
	    else
	    {
	        var speed:Float = 700 / zoom * elapsed;
	        if (FlxG.keys.pressed.LEFT || FlxG.keys.pressed.A) { viewX -= speed; gridDirty = true; layoutDirty = true; }
	        if (FlxG.keys.pressed.RIGHT || FlxG.keys.pressed.D) { viewX += speed; gridDirty = true; layoutDirty = true; }
	        if (FlxG.keys.pressed.UP || FlxG.keys.pressed.W) { viewY -= speed; gridDirty = true; layoutDirty = true; }
	        if (FlxG.keys.pressed.DOWN || FlxG.keys.pressed.S) { viewY += speed; gridDirty = true; layoutDirty = true; }
	        if (FlxG.keys.justPressed.G) { gridOn = !gridOn; gridDirty = true; refreshToggles(); }
	        if (FlxG.keys.justPressed.ONE) setTab(TAB_BUILD);
	        if (FlxG.keys.justPressed.TWO) setTab(TAB_EDIT);
	        if (FlxG.keys.justPressed.THREE) setTab(TAB_DELETE);
	        if (FlxG.keys.justPressed.FOUR) setTab(TAB_LEVEL);
	    }
	    if (FlxG.keys.justPressed.DELETE) deleteSelected();
	    if (FlxG.keys.justPressed.F5) playTest();
	    if (FlxG.keys.justPressed.PLUS) zoomAt(1.25, FlxG.width / 2, panelY / 2);
	    if (FlxG.keys.justPressed.MINUS) zoomAt(0.8, FlxG.width / 2, panelY / 2);
	}
	
	private function handlePointer():Void
	{
	    if (FlxG.mouse.wheel != 0 && !overUi(ptrX, ptrY))
	        zoomAt(FlxG.mouse.wheel > 0 ? 1.15 : 1 / 1.15, ptrX, ptrY);
	
	    if (ptrJustDown)
	    {
	        pressedUi = false;
	        for (b in buttons)
	        {
	            if (b.visible && b.contains(ptrX, ptrY))
	            {
	                b.onClick();
	                pressedUi = true;
	                break;
	            }
	        }
	        if (!pressedUi && overUi(ptrX, ptrY)) pressedUi = true;
	        if (!pressedUi) beginDrag();
	    }
	    else if (ptrDown && dragMode != DRAG_NONE)
	        continueDrag();
	
	    if (ptrJustUp)
	    {
	        if (dragMode != DRAG_NONE) endDrag();
	        pressedUi = false;
	    }
	    lastPtrX = ptrX;
	    lastPtrY = ptrY;
	}

	private function beginDrag():Void
	{
		lastPtrX = ptrX;
		lastPtrY = ptrY;
		dragStartX = ptrX;
		dragStartY = ptrY;
		dragMoved = false;
		var wx:Float = s2wX(ptrX);
		var wy:Float = s2wY(ptrY);

		if (panHeld) { dragMode = DRAG_PAN; return; }

		if (tab == TAB_BUILD)
		{
			if (tool == TOOL_HAND) dragMode = DRAG_PAN;
			else if (tool == TOOL_BLOCK)
			{
				dragMode = DRAG_SIZE;
				blockStartX = snapV(wx);
				blockStartY = snapV(wy);
			}
			else dragMode = DRAG_PLACE;
		}
		else if (tab == TAB_EDIT)
		{
			if (pickAt(wx, wy))
			{
				select(pickKind, pickIndex);
				getBounds(selKind, selIndex);
				dragOffX = wx - bndX;
				dragOffY = wy - bndY;
				dragMode = DRAG_MOVE;
			}
			else dragMode = DRAG_EMPTY;
		}
		else if (tab == TAB_DELETE) dragMode = DRAG_DELETE;
		else dragMode = DRAG_PAN;
	}

	private function continueDrag():Void
	{
		var dx:Float = ptrX - lastPtrX;
		var dy:Float = ptrY - lastPtrY;
		if (!dragMoved && (Math.abs(ptrX - dragStartX) > DRAG_THRESHOLD || Math.abs(ptrY - dragStartY) > DRAG_THRESHOLD))
		{
			dragMoved = true;
			if (dragMode == DRAG_MOVE) pushUndo();
			if (dragMode == DRAG_PLACE || dragMode == DRAG_DELETE || dragMode == DRAG_EMPTY) dragMode = DRAG_PAN;
		}

		if (dragMode == DRAG_PAN)
		{
			viewX -= dx / zoom;
			viewY -= dy / zoom;
			gridDirty = true;
			layoutDirty = true;
		}
		else if (dragMode == DRAG_MOVE && dragMoved)
			moveSelectedTo(s2wX(ptrX) - dragOffX, s2wY(ptrY) - dragOffY);
		else if (dragMode == DRAG_SIZE)
		{
			var x1:Float = snapV(s2wX(ptrX));
			var y1:Float = snapV(s2wY(ptrY));
			placeRect(ghost, Math.min(blockStartX, x1), Math.min(blockStartY, y1), Math.abs(x1 - blockStartX), Math.abs(y1 - blockStartY));
		}
	}

	private function endDrag():Void
	{
		var wx:Float = s2wX(ptrX);
		var wy:Float = s2wY(ptrY);
		if (dragMode == DRAG_PLACE && !dragMoved) placeObject(wx, wy);
		else if (dragMode == DRAG_SIZE) finishBlock(wx, wy);
		else if (dragMode == DRAG_DELETE && !dragMoved)
		{
			if (pickAt(wx, wy)) { select(pickKind, pickIndex); deleteSelected(); }
		}
		else if (dragMode == DRAG_EMPTY && !dragMoved) select(KIND_NONE, -1);
		ghost.visible = false;
		dragMode = DRAG_NONE;
	}

	override public function update(elapsed:Float):Void
	{
	    super.update(elapsed);
	    readPointer();
	    handlePointer();
	    handleKeys(elapsed);
	
	    if (statusTimer > 0)
	    {
	        statusTimer -= elapsed;
	        if (statusTimer <= 0) statusText.text = "";
	    }
	    if (discardArmed)
	    {
	        discardTimer -= elapsed;
	        if (discardTimer <= 0) discardArmed = false;
	    }
	    if (gridDirty) { redrawGrid(); gridDirty = false; }
	    if (layoutDirty) { layoutWorld(); layoutDirty = false; }
	}
}

/** Minimal button: background + centred label, hit-tested manually in screen space. */
class EdButton
{
	public var bg:FlxSprite;
	public var label:FlxText;
	public var onClick:Void->Void;
	public var baseColor:FlxColor;
	public var visible(default, set):Bool = true;

	public function new(x:Float, y:Float, w:Float, h:Float, text:String, onClick:Void->Void, color:FlxColor, size:Int)
	{
		bg = new FlxSprite(x, y);
		bg.makeGraphic(Std.int(w), Std.int(h), FlxColor.WHITE);
		baseColor = color;
		bg.color = color;
		label = new FlxText(x, y, Std.int(w), text, size);
		label.setFormat(null, size, FlxColor.WHITE, CENTER);
		label.y = y + (h - label.height) / 2;
		this.onClick = onClick;
	}

	private function set_visible(v:Bool):Bool
	{
		bg.visible = v;
		label.visible = v;
		return visible = v;
	}

	public function setText(t:String):Void
	{
		label.text = t;
		label.y = bg.y + (bg.height - label.height) / 2;
	}

	public function setHighlight(on:Bool):Void
	{
		bg.color = on ? FlxColor.fromInt(0xFF3C7DD9) : baseColor;
	}

	public function contains(px:Float, py:Float):Bool
	{
		return visible && px >= bg.x && px <= bg.x + bg.width && py >= bg.y && py <= bg.y + bg.height;
	}
}
