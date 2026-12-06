package data.objects;

import flixel.FlxG;
import flixel.FlxObject;
import flixel.util.FlxDirectionFlags;
import flixel.FlxSprite;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.math.FlxMath;

import openfl.utils.Assets;
import haxe.Json;

#if MODS_ALLOWED
import sys.FileSystem;
import sys.io.File;
#end

import data.backend.Paths;

typedef CharacterFile = {
	var charName:String;
	var anim:Array<AnimArray>;
}

typedef AnimArray = {
	var name:String;
	var image:String;
	var prefix:String;
	var offsets:Array<Int>;
	var loop:Bool;
	var scale:Float;
	var fps:Int;
	var indices:Array<Int>;
}

/**
 * Player with Sonic (Mega Drive) style movement.
 *
 * Constants come from the Sonic Physics Guide (px/frame at 60 fps), converted to
 * px/second and multiplied by `physicsScale` to fit this game's sprite size.
 * A character JSON may set "physicsScale" to override it.
 *
 * Implemented: slow acceleration / strong braking, skidding, friction, rolling,
 * crouch + spin dash (with charge decay), variable-height jump, air acceleration,
 * air drag, speed-scaled animations. The old X/SHIFT boost is kept on top.
 *
 * Optional animation names (first one found is used):
 *   idle, waiting, walking/walk, running/run, dash/peelout, skid/brake,
 *   spinning/roll, spindash, jump, fall, crouch/down, lookup/up, power
 */
class Player extends FlxSprite
{
	public static final DEFAULT_CHARACTER:String = 'Ellawy';
	private static inline var FPS:Float = 60;

	public var curCharacter:String = DEFAULT_CHARACTER;
	public var animOffsets:Map<String, Array<Dynamic>> = new Map<String, Array<Dynamic>>();
	public var animScales:Map<String, Float> = new Map<String, Float>();
	public var animBaseFps:Map<String, Float> = new Map<String, Float>();
	public var animationsArray:Array<AnimArray> = [];

	public var isPartner:Bool = false;
	public var followTarget:Player = null;
	public var partnerFlipDeadzone:Float = 12;
	public var partnerFollowDistance:Float = 50;
	public var partnerJumpCooldown:Float = 0;
	public var partnerCommittedSide:Int = 0;
	public var partnerLookUpTimer:Float = 0;
	public var partnerLookDownTimer:Float = 0;
	public var partnerLookUpHold:Float = 0;
	public var partnerLookDownHold:Float = 0;
	public var partnerSpindashDelay:Float = 0;
	public var partnerWasSpindashing:Bool = false;
	public var bodyWidth:Float = 0;
	public var bodyHeight:Float = 0;
	public var debugMode:Bool = ClientPrefs.getGameplaySetting("debugMode");

	// ---- Sonic physics (px/second, derived by applyPhysicsScale) ----
	public var physicsScale:Float = 2.0;
	public var moveSpeed:Float = 720;
	public var maxMoveSpeed:Float = 720; // Sonic "top speed"; PlayState scales this for the partner
	public var moveAcceleration:Float = 0;
	public var moveFriction:Float = 0;
	public var accelerationSpeed:Float = 0;
	public var decelerationSpeed:Float = 0;
	public var frictionSpeed:Float = 0;
	public var airAcceleration:Float = 0;
	public var rollFrictionSpeed:Float = 0;
	public var rollDecelerationSpeed:Float = 0;
	public var jumpSpeed:Float = 0;
	public var jumpReleaseSpeed:Float = 0;
	public var gravityForce:Float = 0;
	public var maxFallSpeed:Float = 1000;
	public var skidSpeed:Float = 0;
	public var rollStartSpeed:Float = 0;
	public var rollEndSpeed:Float = 0;
	public var spindashBaseSpeed:Float = 0;
	public var airDragLimitY:Float = 0;
	public var airDragMinX:Float = 0;
	public var hardSpeedCap:Float = 2000;

	// ---- Boost (X / SHIFT) ----
	public var boostEnergy:Float = 100;
	public var maxBoostEnergy:Float = 100;
	public var isBoosting:Bool = false;
	public var boostDrainRate:Float = 34;
	public var boostRechargeRate:Float = 22;
	public var boostSpeedMultiplier:Float = 1.65;
	public var boostAccelerationMultiplier:Float = 3;

	// ---- State ----
	public var canMove:Bool = true;
	public var grounded:Bool = false;
	public var moveDirection:Int = 0;
	public var isJumping:Bool = false;
	public var hasJumped:Bool = false;
	public var isRolling:Bool = false;
	public var isSkidding:Bool = false;
	public var isCrouching:Bool = false;
	public var isSpindashing:Bool = false;
	public var lastUpPressed:Bool = false;
	public var lastDownPressed:Bool = false;
	public var lastPowerPressed:Bool = false;
	public var spindashCharge:Int = 0;
	public var spindashPower:Float = 0;

	private var lastMovementAnimation:String = "";
	private var jsonPhysicsScale:Float = 0;
	private var idleTimer:Float = 0;
	private static inline var IDLE_WAIT_TIME:Float = 4.0;
	public static inline var PARTNER_LOOK_DELAY:Float = 0.5;
	public static inline var PARTNER_LOOK_MIN_HOLD:Float = 0.5;
	public static inline var PARTNER_SPINDASH_REACT:Float = 0.35;

	public function new(x:Float, y:Float, character:String = 'Ellawy', ?isPartner:Bool = false)
	{
		super(x, y);
		this.isPartner = isPartner;

		if (character == null || character.length == 0)
			character = DEFAULT_CHARACTER;

		curCharacter = character;
		loadCharacter();

		var key:String = curCharacter.toLowerCase();
		if (jsonPhysicsScale > 0) physicsScale = jsonPhysicsScale;
		else if (key == 'ellawy') physicsScale = 820 / 360; // keeps Ellawy's old 820 px/s top speed
		else if (key == 'hamedo') physicsScale = 2.0; // 720 px/s, as before

		applyPhysicsScale();
		setupPhysics();
	}

	/** Converts the Sonic constants (px/frame @60fps) to this game's pixel scale. */
	public function applyPhysicsScale():Void
	{
		var s:Float = physicsScale;
		var f:Float = FPS;
		var f2:Float = FPS * FPS;

		accelerationSpeed = 0.046875 * f2 * s;
		decelerationSpeed = 0.5 * f2 * s;
		frictionSpeed = 0.046875 * f2 * s;
		airAcceleration = 0.09375 * f2 * s;
		rollFrictionSpeed = 0.0234375 * f2 * s;
		rollDecelerationSpeed = 0.125 * f2 * s;
		gravityForce = 0.21875 * f2 * s;
		jumpSpeed = 6.5 * f * s;
		jumpReleaseSpeed = 4 * f * s;
		maxMoveSpeed = 6 * f * s;
		moveSpeed = maxMoveSpeed;
		moveAcceleration = accelerationSpeed;
		moveFriction = frictionSpeed;
		skidSpeed = 4 * f * s;
		rollStartSpeed = 1.03125 * f * s;
		rollEndSpeed = 0.5 * f * s;
		spindashBaseSpeed = 8 * f * s;
		airDragLimitY = -4 * f * s;
		airDragMinX = 0.125 * f * s;
		maxFallSpeed = 16 * f * s;
		hardSpeedCap = 16 * f * s;
	}

	private function loadCharacter():Void
	{
		var jsonKey:String = 'characters/$curCharacter/$curCharacter.json';
		var loaded:Bool = false;

		try {
			var jsonText:String = Paths.getTextFromFile(jsonKey, false);
			if (jsonText != null)
			{
				var parsed:Dynamic = Json.parse(jsonText);
				loadCharacterFile(parsed);
				loaded = true;
				trace('[Player] Loaded character JSON: $jsonKey');
			} else {
				var lowerKey:String = curCharacter.toLowerCase();
				var lowerJsonKey:String = 'characters/$lowerKey/$lowerKey.json';
				jsonText = Paths.getTextFromFile(lowerJsonKey, false);
				if (jsonText != null)
				{
					var parsed:Dynamic = Json.parse(jsonText);
					loadCharacterFile(parsed);
					loaded = true;
					trace('[Player] Loaded character JSON (Lowercase Fallback): $lowerJsonKey');
				}
			}
		} catch (e:Dynamic) {
			trace('[Player] Could not parse character "$curCharacter": $e');
		}

		if (!loaded) {
			trace('[Player] Character JSON not found for: $curCharacter');
		}

		setupPhysics();

		if (animation.exists('idle'))
		{
			playAnim('idle');
			lastMovementAnimation = 'idle';
		} else if (animationsArray != null && animationsArray.length > 0) {
			var firstAnimation:String = animationsArray[0].name;
			if (animation.exists(firstAnimation))
			{
				playAnim(firstAnimation);
				lastMovementAnimation = firstAnimation;
			}
		}
	}

	public function loadCharacterFile(json:CharacterFile):Void
	{
		if (json == null) {
			trace('[Player] loadCharacterFile received null JSON');
			return;
		}

		if (Reflect.hasField(json, "physicsScale"))
		{
			var ps:Float = Std.parseFloat(Std.string(Reflect.field(json, "physicsScale")));
			if (!Math.isNaN(ps) && ps > 0) jsonPhysicsScale = ps;
		}

		scale.set(1, 1);
		updateHitbox();
		animationsArray = json.anim;
		if (animationsArray == null) animationsArray = [];

		for (anim in animationsArray)
		{
			if (anim == null) continue;

			var animName:String = anim.name;
			var imageName:String = anim.image;
			var animPrefix:String = anim.prefix;
			var animFps:Int = anim.fps;
			var animLoop:Bool = anim.loop;
			var animIndices:Array<Int> = anim.indices;
			var animScale:Float = anim.scale;

			if (animName == null || animName.length == 0) continue;
			if (imageName == null || imageName.length == 0) imageName = curCharacter;
			if (animPrefix == null || animPrefix.length == 0) animPrefix = animName;
			if (animFps <= 0) animFps = 12;
			if (animScale <= 0) animScale = 1;

			animScales.set(animName, animScale);
			animBaseFps.set(animName, animFps);
			var assetKey:String = '$curCharacter/$imageName';
			trace('[Player] Requesting Atlas for assetKey: "$assetKey"');

			try {
				if (frames == null) {
					var spriteMap:FlxAtlasFrames = Paths.getCharacterSparrowAtlas(assetKey, false);
					if (spriteMap != null) {
						frames = spriteMap;
						trace('[Player] SUCCESS: Atlas loaded for "$assetKey"');
					} else {
						trace('[Player] FAILED: Atlas returned null for "$assetKey"');
					}
				}
			} catch (e:Dynamic) {
				trace('[Player] EXCEPTION loading Atlas for "$assetKey": $e');
			}

			if (animIndices != null && animIndices.length > 0)
				animation.addByIndices(animName, animPrefix, animIndices, "", animFps, animLoop);
			else
				animation.addByPrefix(animName, animPrefix, animFps, animLoop);

			if (anim.offsets != null && anim.offsets.length >= 2)
				addOffset(animName, anim.offsets[0], anim.offsets[1]);
			else
				addOffset(animName, 0, 0);
		}
	}

	public function setupPhysics():Void
	{
		acceleration.x = 0;
		acceleration.y = gravityForce;
		maxVelocity.x = hardSpeedCap;
		maxVelocity.y = maxFallSpeed;
		drag.set(0, 0); // friction is handled manually (Sonic style)
		immovable = false;
		allowCollisions = FlxDirectionFlags.ANY;
	}

	private inline function signOf(v:Float):Int
	{
		return v > 0 ? 1 : (v < 0 ? -1 : 0);
	}

	public function moveCharacter(direction:Float, jumpPressed:Bool, upPressed:Bool, downPressed:Bool, powerPressed:Bool, jumpHeld:Bool = false):Void
	{
		var dt:Float = FlxG.elapsed;
		var onGround:Bool = grounded || isTouching(FlxDirectionFlags.FLOOR);

		lastUpPressed = upPressed;
	    lastDownPressed = downPressed;
	    lastPowerPressed = powerPressed;

		if (!canMove)
		{
			isBoosting = false;
			isSkidding = false;
			isCrouching = false;
			isSpindashing = false;
			boostEnergy = Math.min(maxBoostEnergy, boostEnergy + boostRechargeRate * dt);
			stopHorizontalMovement();
			updateMovementAnimation(upPressed, downPressed, jumpPressed, powerPressed);
			return;
		}

		if (direction < -1) direction = -1;
		if (direction > 1) direction = 1;
		var inputDir:Int = direction < 0 ? -1 : (direction > 0 ? 1 : 0);
		if (inputDir != 0) moveDirection = inputDir;
		if (inputDir != 0 || jumpPressed || upPressed || downPressed || powerPressed)
			idleTimer = 0;

		// ---------- Crouch + spin dash ----------
		isCrouching = onGround && downPressed && !isRolling && !isSpindashing && Math.abs(velocity.x) < 10;
		if (onGround && (isCrouching || isSpindashing))
		{
			isBoosting = false;
			boostEnergy = Math.min(maxBoostEnergy, boostEnergy + boostRechargeRate * dt);
			isSkidding = false;
			velocity.x = 0;

			if (!isSpindashing && jumpPressed)
			{
				isSpindashing = true;
				spindashPower = 0;
			}

			if (isSpindashing)
			{
				if (jumpPressed) spindashPower = Math.min(8, spindashPower + 2);
				// charge slowly bleeds off (Sonic: charge -= floor(charge / 0.125) / 256 per frame)
				spindashPower -= (Math.floor(spindashPower / 0.125) / 256) * (dt * FPS);
				if (spindashPower < 0) spindashPower = 0;
				spindashCharge = Std.int(spindashPower);

				if (!downPressed)
				{
					var launchDir:Int = flipX ? -1 : 1;
					velocity.x = launchDir * (8 + Math.floor(spindashPower) / 2) * FPS * physicsScale;
					isSpindashing = false;
					isRolling = true;
					spindashPower = 0;
					spindashCharge = 0;
				}
			}
			else if (inputDir != 0)
			{
				flipX = inputDir < 0;
			}

			updateMovementAnimation(upPressed, downPressed, jumpPressed, powerPressed);
			return;
		}
		isSpindashing = false;
		spindashPower = 0;
		spindashCharge = 0;

		// ---------- Start rolling ----------
		if (onGround && !isRolling && downPressed && Math.abs(velocity.x) >= rollStartSpeed)
			isRolling = true;

		// ---------- Boost ----------
		isBoosting = powerPressed && inputDir != 0 && boostEnergy > 0 && !isRolling;
		if (isBoosting)
			boostEnergy = Math.max(0, boostEnergy - boostDrainRate * dt);
		else
			boostEnergy = Math.min(maxBoostEnergy, boostEnergy + boostRechargeRate * dt);
		var topSpeed:Float = isBoosting ? maxMoveSpeed * boostSpeedMultiplier : maxMoveSpeed;
		var accelMul:Float = isBoosting ? boostAccelerationMultiplier : 1;

		// ---------- Jump ----------
		if (jumpPressed && onGround)
		{
			velocity.y = -jumpSpeed;
			grounded = false;
			isJumping = true;
			hasJumped = true;
			isRolling = false;
			isSkidding = false;
			onGround = false;
		}

		if (onGround)
		{
			var moveSign:Int = signOf(velocity.x);

			if (isRolling)
			{
				isSkidding = false;
				if (moveSign != 0)
				{
					var slow:Float = rollFrictionSpeed;
					if (inputDir != 0 && inputDir != moveSign) slow += rollDecelerationSpeed;
					var mag:Float = Math.abs(velocity.x) - slow * dt;
					if (mag < 0) mag = 0;
					velocity.x = moveSign * mag;
				}
				if (Math.abs(velocity.x) < rollEndSpeed) isRolling = false;
			}
			else if (inputDir != 0)
			{
				isSkidding = false;
				if (moveSign != 0 && inputDir != moveSign)
				{
					// braking / turning around
					if (Math.abs(velocity.x) >= skidSpeed) isSkidding = true;
					velocity.x += inputDir * decelerationSpeed * dt;
					if (signOf(velocity.x) != moveSign)
					{
						velocity.x = inputDir * rollEndSpeed; // Sonic restarts at 0.5 px/frame in the new direction
						isSkidding = false;
					}
				}
				else if (Math.abs(velocity.x) < topSpeed)
				{
					velocity.x += inputDir * accelerationSpeed * accelMul * dt;
					if (Math.abs(velocity.x) > topSpeed) velocity.x = inputDir * topSpeed;
				}
				else if (!isBoosting)
				{
					// over top speed (boost ran out): bleed back down to top speed
					var over:Float = Math.abs(velocity.x) - frictionSpeed * 4 * dt;
					if (over < topSpeed) over = topSpeed;
					velocity.x = signOf(velocity.x) * over;
				}

				if (!isSkidding) flipX = inputDir < 0;
			}
			else
			{
				isSkidding = false;
				if (moveSign != 0)
				{
					var left:Float = Math.abs(velocity.x) - frictionSpeed * dt;
					if (left < 0) left = 0;
					velocity.x = moveSign * left;
				}
			}
		}
		else
		{
			isSkidding = false;

			// variable jump height: releasing the button caps the upward speed
			if (isJumping && !jumpHeld && velocity.y < -jumpReleaseSpeed)
				velocity.y = -jumpReleaseSpeed;

			if (inputDir != 0)
			{
				if (inputDir < 0 && velocity.x > -topSpeed)
				{
					velocity.x -= airAcceleration * accelMul * dt;
					if (velocity.x < -topSpeed) velocity.x = -topSpeed;
				}
				else if (inputDir > 0 && velocity.x < topSpeed)
				{
					velocity.x += airAcceleration * accelMul * dt;
					if (velocity.x > topSpeed) velocity.x = topSpeed;
				}
				flipX = inputDir < 0;
			}

			// air drag while rising
			if (velocity.y < 0 && velocity.y > airDragLimitY && Math.abs(velocity.x) >= airDragMinX)
				velocity.x *= Math.pow(0.96875, dt * FPS);
		}

		if (velocity.x > hardSpeedCap) velocity.x = hardSpeedCap;
		else if (velocity.x < -hardSpeedCap) velocity.x = -hardSpeedCap;

		updateMovementAnimation(upPressed, downPressed, jumpPressed, powerPressed);
	}

	private function stopHorizontalMovement():Void
	{
		if (Math.abs(velocity.x) < 10) {
			velocity.x = 0;
			return;
		}

		var mag:Float = Math.abs(velocity.x) - decelerationSpeed * FlxG.elapsed;
		if (mag < 0) mag = 0;
		velocity.x = signOf(velocity.x) * mag;
	}

	/** Plays the first animation in the list that exists. Returns false if none do. */
	private function playFirst(names:Array<String>):Bool
	{
		for (n in names)
		{
			if (!animation.exists(n)) continue;
			if (animation.curAnim == null || animation.curAnim.name != n)
				playAnim(n);
			lastMovementAnimation = n;
			return true;
		}
		return false;
	}

	/** Sonic's walk/run/roll animations speed up with ground speed. */
	private function applyAnimationSpeed(factor:Float):Void
	{
		if (animation.curAnim == null) return;
		var name:String = animation.curAnim.name;
		var base:Float = animBaseFps.exists(name) ? animBaseFps.get(name) : animation.curAnim.frameRate;
		animation.curAnim.frameRate = Math.max(2, base * factor);
	}

	public function updateMovementAnimation(upPressed:Bool, downPressed:Bool, jumpPressed:Bool, powerPressed:Bool):Void
	{
		var onGround:Bool = grounded || isTouching(FlxDirectionFlags.FLOOR);
		var speedAbs:Float = Math.abs(velocity.x);
		var speedRatio:Float = Math.min(1.5, speedAbs / Math.max(maxMoveSpeed, 1));
		var speedFactor:Float = 1;

		if (isSpindashing)
		{
			playFirst(['spindash', 'spinning', 'roll', 'idle']);
			speedFactor = 1.2 + spindashPower * 0.15;
		}
		else if (isRolling || (!onGround && (isJumping || hasJumped)))
		{
			playFirst(['spinning', 'roll', 'jump', 'idle']);
			speedFactor = 0.8 + speedRatio;
		}
		else if (!onGround)
		{
			playFirst(['fall', 'jump', 'idle']);
		}
		else if (isSkidding)
		{
			if (!playFirst(['skid', 'brake', 'stop']))
				playFirst(['walking', 'walk', 'idle']);
		}
		else if (isCrouching)
		{
			playFirst(['crouch', 'down', 'idle']);
		}
		else if (speedAbs <= 10)
		{
			if (upPressed) playFirst(['lookup', 'up', 'idle']);
			else if (downPressed) playFirst(['crouch', 'down', 'idle']);
			else if (powerPressed) playFirst(['power', 'idle']);
			else if (idleTimer >= IDLE_WAIT_TIME) playFirst(['waiting', 'idle']);
			else playFirst(['idle', 'waiting']);
		}
		else if (isBoosting && speedAbs > maxMoveSpeed * 1.02)
		{
			playFirst(['dash', 'peelout', 'spinning', 'running', 'run', 'walking']);
			speedFactor = 1 + speedRatio * 0.5;
		}
		else if (speedAbs >= maxMoveSpeed * 0.75)
		{
			playFirst(['running', 'run', 'walking', 'walk', 'idle']);
			speedFactor = 0.9 + speedRatio * 0.6;
		}
		else
		{
			playFirst(['walking', 'walk', 'running', 'run', 'idle']);
			speedFactor = 0.6 + speedRatio * 1.4;
		}

		applyAnimationSpeed(speedFactor);
	}

	public function updateGroundState():Void
	{
		grounded = isTouching(FlxDirectionFlags.FLOOR) || touching.has(FlxDirectionFlags.FLOOR);
		if (grounded) {
			isJumping = false;
			hasJumped = false;
		}
	}

	public function playAnim(AnimName:String, Force:Bool = false, Reversed:Bool = false, Frame:Int = 0):Void
	{
		if (!animation.exists(AnimName)) return;
		animation.play(AnimName, Force, Reversed, Frame);

		if (animScales.exists(AnimName)) {
			var s:Float = animScales.get(AnimName);
			scale.set(s, s);
		}

		if (bodyWidth <= 0 || bodyHeight <= 0) {
			updateHitbox();
			bodyWidth = width;
			bodyHeight = height;
		} else {
			width = bodyWidth;
			height = bodyHeight;
		}

		origin.set(frameWidth * 0.5, frameHeight * 0.5);

		if (animOffsets.exists(AnimName))
			offset.set(animOffsets.get(AnimName)[0], animOffsets.get(AnimName)[1]);
		else
			offset.set(0, 0);
	}

	public function addOffset(name:String, x:Float = 0, y:Float = 0):Void
	{
		animOffsets.set(name, [x, y]);
	}

	override public function update(elapsed:Float):Void
	{
		// Flixel clamps velocity to maxVelocity; spin dash / boost exceed top speed, so keep it high.
		maxVelocity.x = hardSpeedCap;
		maxVelocity.y = maxFallSpeed;

		super.update(elapsed);

		if (bodyWidth > 0 && bodyHeight > 0 && (width != bodyWidth || height != bodyHeight))
		{
			width = bodyWidth;
			height = bodyHeight;
		}

		if (velocity.y > maxFallSpeed) velocity.y = maxFallSpeed;
		if (Math.abs(velocity.x) <= 10 && (grounded || isTouching(FlxDirectionFlags.FLOOR)))
			idleTimer += elapsed;
		else
			idleTimer = 0;
	}

	public function snapToFloorTop(floor:FlxSprite):Void
	{
		if (floor == null || !floor.exists || velocity.y < 0) return;
		if (x + width <= floor.x || x >= floor.x + floor.width) return;

		var top:Float = floor.y;
		var feet:Float = y + height;
		var prevFeet:Float = last.y + height;

		if (feet > top && prevFeet <= top + 2)
		{
			y = top - height;
			velocity.y = 0;
			touching |= FlxDirectionFlags.FLOOR;
		}
	}

	public function updatePartnerAI(elapsed:Float):Void
	{
	    if (followTarget == null) return;
	    if (partnerJumpCooldown > 0) partnerJumpCooldown -= elapsed;
	    var myCenterX:Float = x + width * 0.5;
	    var targetCenterX:Float = followTarget.x + followTarget.width * 0.5;
	    var centerDiff:Float = targetCenterX - myCenterX;
	    var isOnGround:Bool = grounded || isTouching(FlxDirectionFlags.FLOOR);
	    if (centerDiff < -partnerFlipDeadzone) flipX = true;
	    else if (centerDiff > partnerFlipDeadzone) flipX = false;
	    var targetMoving:Bool = Math.abs(followTarget.velocity.x) > 60;
	    if (targetMoving)
	        partnerCommittedSide = followTarget.velocity.x > 0 ? -1 : 1;
	    else if (partnerCommittedSide == 0)
	        partnerCommittedSide = centerDiff > 0 ? -1 : 1;
	    var targetStationary:Bool = Math.abs(followTarget.velocity.x) < 10;
	    if (isOnGround && followTarget.lastUpPressed && targetStationary) 
	        partnerLookUpTimer += elapsed;
	    else 
	        partnerLookUpTimer = 0;
	    if (isOnGround && followTarget.lastDownPressed && !followTarget.isSpindashing && targetStationary) 
	        partnerLookDownTimer += elapsed;
	    else 
	        partnerLookDownTimer = 0;
	    if (partnerLookUpTimer >= PARTNER_LOOK_DELAY) 
	    { 
	        partnerLookUpHold = PARTNER_LOOK_MIN_HOLD; 
	        partnerLookUpTimer = 0; 
	    }
	    if (partnerLookDownTimer >= PARTNER_LOOK_DELAY) 
	    { 
	        partnerLookDownHold = PARTNER_LOOK_MIN_HOLD; 
	        partnerLookDownTimer = 0; 
	    }
	    if (partnerLookUpHold > 0) partnerLookUpHold -= elapsed;
	    if (partnerLookDownHold > 0) partnerLookDownHold -= elapsed;
	    var targetSpindashing:Bool = followTarget.isSpindashing;
	    if (targetSpindashing && !partnerWasSpindashing && isOnGround)
	        partnerSpindashDelay = PARTNER_SPINDASH_REACT;
	    partnerWasSpindashing = targetSpindashing;
	    if (partnerSpindashDelay > 0)
	    {
	        partnerSpindashDelay -= elapsed;
	        if (partnerSpindashDelay <= 0 && followTarget.isSpindashing && isOnGround)
	        {
	            isSpindashing = true;
	            spindashPower = 0;
	        }
	    }
	    if (isSpindashing)
	    {
	        if (!followTarget.isSpindashing)
	            releasePartnerSpindash();
	        else
	        {
	            velocity.x = 0;
	            spindashPower = Math.min(8, spindashPower + elapsed * 14);
	            spindashCharge = Std.int(spindashPower);
	        }
	    }
		
	    var mirroringLook:Bool = (partnerLookUpHold > 0 || partnerLookDownHold > 0) && isOnGround && !isSpindashing;
	    var idealX:Float = followTarget.x + partnerCommittedSide * partnerFollowDistance;
	    var diffX:Float = idealX - x;
	    var minGap:Float = (width + followTarget.width) * 0.5 + 8;
	    var tooClose:Bool = Math.abs(centerDiff) < minGap;
	
	    var aheadOfTarget:Bool = targetMoving
	        && ((followTarget.velocity.x > 0 && myCenterX > targetCenterX)
	        || (followTarget.velocity.x < 0 && myCenterX < targetCenterX));
	
	    var chaseDir:Int = 0;
	    if (!isSpindashing && !mirroringLook && Math.abs(diffX) > 34)
	    {
	        chaseDir = diffX > 0 ? 1 : -1;
	        if (tooClose && ((chaseDir > 0 && centerDiff > 0) || (chaseDir < 0 && centerDiff < 0)))
	            chaseDir = 0;
	        if (aheadOfTarget && Math.abs(centerDiff) < 140)
	            chaseDir = 0;
	    }
	
	    if (chaseDir != 0)
	    {
	        moveDirection = chaseDir;
	        var partnerTop:Float = moveSpeed * 0.9;
	        var rate:Float = (velocity.x * chaseDir < 0) ? decelerationSpeed : accelerationSpeed * 3;
	        if (velocity.x * chaseDir < partnerTop)
	        {
	            velocity.x += chaseDir * rate * elapsed;
	            if (velocity.x * chaseDir > partnerTop) velocity.x = chaseDir * partnerTop;
	        }
	    }
	    else if (!isSpindashing)
	    {
	        var mag:Float = Math.abs(velocity.x) - frictionSpeed * 3 * elapsed;
	        if (mag < 0) mag = 0;
	        velocity.x = signOf(velocity.x) * mag;
	    }
	
	    var heightDiff:Float = y - followTarget.y;
	    var targetInAir:Bool = !followTarget.grounded && !followTarget.isTouching(FlxDirectionFlags.FLOOR);
	    var playerJustJumped:Bool = followTarget.isJumping && followTarget.hasJumped;
	    
	    if (isOnGround && partnerJumpCooldown <= 0 && !isSpindashing
	        && (targetInAir || playerJustJumped || heightDiff < -80)
	        && Math.abs(centerDiff) < 240 && heightDiff < 170 && heightDiff > -60)
	    {
	        velocity.y = -jumpSpeed * 0.95;
	        grounded = false;
	        isJumping = true;
	        hasJumped = true;
	        partnerJumpCooldown = 0.5;
	    }
	
	    updateMovementAnimation(
	        partnerLookUpHold > 0 && !isSpindashing, 
	        partnerLookDownHold > 0 && !isSpindashing, 
	        false, 
	        followTarget.isBoosting
	    );
	}
	
	private function releasePartnerSpindash():Void
	{
	    isSpindashing = false;
	    var launchSpeed:Float = (8 + Math.floor(spindashPower) / 2) * FPS * physicsScale;
	    var launchDir:Int = followTarget.flipX ? -1 : 1;
	    velocity.x = launchDir * launchSpeed;
	    isRolling = true;
	    spindashPower = 0;
	    spindashCharge = 0;
	}
}
