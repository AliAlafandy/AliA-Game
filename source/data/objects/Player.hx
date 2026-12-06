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

class Player extends FlxSprite
{
	public static final DEFAULT_CHARACTER:String = 'Ellawy';

	public var curCharacter:String = DEFAULT_CHARACTER;
	public var animOffsets:Map<String, Array<Dynamic>> = new Map<String, Array<Dynamic>>();
	public var animScales:Map<String, Float> = new Map<String, Float>();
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

	public var moveSpeed:Float = 260;
	public var maxMoveSpeed:Float = 260;
	public var boostEnergy:Float = 100;
	public var maxBoostEnergy:Float = 100;
	public var isBoosting:Bool = false;
	public var boostDrainRate:Float = 34;
	public var boostRechargeRate:Float = 22;
	public var boostSpeedMultiplier:Float = 1.65;
	public var moveAcceleration:Float = 1800;
	public var moveFriction:Float = 2200;

	public var jumpSpeed:Float = 560;
	public var gravityForce:Float = 1500;
	public var maxFallSpeed:Float = 1000;

	public var canMove:Bool = true;
	public var grounded:Bool = false;
	public var moveDirection:Int = 0;
	private var lastMovementAnimation:String = "";
	public var isJumping:Bool = false;
	public var hasJumped:Bool = false;
	public var lastUpPressed:Bool = false;
	public var lastDownPressed:Bool = false;
	public var lastPowerPressed:Bool = false;

	public static inline var PARTNER_LOOK_DELAY:Float = 0.45;
	public static inline var PARTNER_LOOK_MIN_HOLD:Float = 0.4;
	public static inline var PARTNER_SPINDASH_REACT:Float = 0.35;
	
	public var isSpindashing:Bool = false;
	public var spindashCharge:Int = 0;
	public var spindashMaxCharge:Int = 8;
	
	private var idleTimer:Float = 0;
	private static inline var IDLE_TIMEOUT:Float = 300.0;

	public function new(x:Float, y:Float, character:String = 'Ellawy', ?isPartner:Bool = false)
	{
		super(x, y);
		this.isPartner = isPartner;

		if (character == null || character.length == 0)
			character = DEFAULT_CHARACTER;

		curCharacter = character;
		loadCharacter();

		if (curCharacter.toLowerCase() == 'ellawy')
		{
			moveSpeed = 820;
			maxMoveSpeed = 820;
			moveAcceleration = 3200;
			moveFriction = 1050;
			jumpSpeed = 620;
			maxFallSpeed = 1150;
			setupPhysics();
		}
		else if (curCharacter.toLowerCase() == 'hamedo')
		{
			moveSpeed = 720;
			maxMoveSpeed = 720;
			moveAcceleration = 2800;
			moveFriction = 1050;
			jumpSpeed = 620;
			maxFallSpeed = 1150;
			setupPhysics();
		}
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
		acceleration.y = gravityForce;
		maxVelocity.x = maxMoveSpeed;
		maxVelocity.y = maxFallSpeed;
		drag.x = moveFriction;
		immovable = false;
		allowCollisions = FlxDirectionFlags.ANY;
	}

	public function moveCharacter(direction:Float, jumpPressed:Bool, upPressed:Bool, downPressed:Bool, powerPressed:Bool):Void
	{
		lastUpPressed = upPressed;
	    lastDownPressed = downPressed;
	    lastPowerPressed = powerPressed;
		
		if (!canMove)
		{
			isBoosting = false;
			boostEnergy = Math.min(maxBoostEnergy, boostEnergy + boostRechargeRate * FlxG.elapsed);
			maxVelocity.x = maxMoveSpeed;
			stopHorizontalMovement();
			updateMovementAnimation(upPressed, downPressed, jumpPressed, powerPressed);
			return;
		}

		if (direction != 0 || jumpPressed || upPressed || downPressed || powerPressed)
			idleTimer = 0;

		if (direction < -1) direction = -1;
		if (direction > 1) direction = 1;

		if (direction < 0) { moveDirection = -1; flipX = true; }
		else if (direction > 0) { moveDirection = 1; flipX = false; }

		isBoosting = powerPressed && direction != 0 && boostEnergy > 0;
		if (isBoosting)
			boostEnergy = Math.max(0, boostEnergy - boostDrainRate * FlxG.elapsed);
		else
			boostEnergy = Math.min(maxBoostEnergy, boostEnergy + boostRechargeRate * FlxG.elapsed);
		var targetMoveSpeed:Float = isBoosting ? maxMoveSpeed * boostSpeedMultiplier : moveSpeed;
		maxVelocity.x = isBoosting ? maxMoveSpeed * boostSpeedMultiplier : maxMoveSpeed;

		var isOnGround:Bool = grounded || isTouching(FlxDirectionFlags.FLOOR);
		if (isOnGround && Math.abs(velocity.x) <= 20)
		{
			if (downPressed && jumpPressed) {
				isSpindashing = true;
				velocity.x = 0;
			} else if (isSpindashing && jumpPressed) {
				if (spindashCharge < spindashMaxCharge)
				{
					spindashCharge++;
				}
			} else if (!downPressed && isSpindashing) {
				isSpindashing = false;
				var launchSpeed = 900 + (spindashCharge * 100);
				var launchDir = moveDirection != 0 ? moveDirection : (flipX ? -1 : 1);
				velocity.x = launchDir * launchSpeed;
				spindashCharge = 0;
			} else {
				isSpindashing = false;
				spindashCharge = 0;
			}
		} else {
			isSpindashing = false;
			spindashCharge = 0;
		}

		if (jumpPressed && isOnGround && !isSpindashing)
		{
			velocity.y = -jumpSpeed;
			grounded = false;
			isJumping = true;
			hasJumped = true;
		}

		if (!isSpindashing)
		{
			if (direction != 0) {
				var accelerationBlend:Float = 1 - Math.exp(-moveAcceleration * FlxG.elapsed / Math.max(targetMoveSpeed, 1));
				velocity.x = FlxMath.lerp(velocity.x, direction * targetMoveSpeed, accelerationBlend);
			} else {
				if (velocity.x > 0) {
					velocity.x -= moveFriction * FlxG.elapsed;
					if (velocity.x < 0) velocity.x = 0;
				} else if (velocity.x < 0) {
					velocity.x += moveFriction * FlxG.elapsed;
					if (velocity.x > 0) velocity.x = 0;
				}
			}
		}

		updateMovementAnimation(upPressed, downPressed, jumpPressed, powerPressed);
	}

	private function stopHorizontalMovement():Void
	{
		if (Math.abs(velocity.x) < 10) {
			velocity.x = 0;
			return;
		}

		if (velocity.x > 0) {
			velocity.x -= moveFriction * FlxG.elapsed;
			if (velocity.x < 0) velocity.x = 0;
		} else {
			velocity.x += moveFriction * FlxG.elapsed;
			if (velocity.x > 0) velocity.x = 0;
		}
	}

	public function updateMovementAnimation(upPressed:Bool, downPressed:Bool, jumpPressed:Bool, powerPressed:Bool):Void
	{
		var isOnGround:Bool = grounded || isTouching(FlxDirectionFlags.FLOOR);
	
		if (isSpindashing || (isOnGround && Math.abs(velocity.x) > moveSpeed))
		{
			playMovementAnimation('spinning', 'idle');
			return;
		}

		if (!isOnGround)
		{
			if (isJumping || hasJumped) {
				playMovementAnimation('spinning', 'jump');
			} else {
				playMovementAnimation('fall', 'idle');
			}
			return;
		}
		
		if (isOnGround && Math.abs(velocity.x) <= 10)
		{
			if (upPressed) {
				playMovementAnimation('up', 'idle');
				return;
			}
			if (downPressed) {
				playMovementAnimation('down', 'idle');
				return;
			}
			if (powerPressed) {
				playMovementAnimation('power', 'running');
			}
		}
	
		if (isOnGround && Math.abs(velocity.x) > moveSpeed * 0.75)
		{
			if (animation.exists('running') || animation.exists('run')) {
				playMovementAnimation('running', 'run');
				return;
			}
		}
		
		if (isOnGround && Math.abs(velocity.x) > 10)
		{
			playMovementAnimation('walking', 'walk');
			return;
		}
		
		if (isOnGround) {
			playMovementAnimation('idle', 'waiting');
		}
	}

	private function playMovementAnimation(preferred:String, fallback:String):Void
	{
		var animationName:String = preferred;
		if (!animation.exists(animationName)) animationName = fallback;
		if (!animation.exists(animationName)) return;

		if (lastMovementAnimation == animationName) return;

		playAnim(animationName);
		lastMovementAnimation = animationName;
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
	    if (isOnGround && followTarget.lastUpPressed) partnerLookUpTimer += elapsed;
	    else partnerLookUpTimer = 0;
	    if (isOnGround && followTarget.lastDownPressed && !followTarget.isSpindashing) partnerLookDownTimer += elapsed;
	    else partnerLookDownTimer = 0;
	    if (partnerLookUpTimer >= PARTNER_LOOK_DELAY) { partnerLookUpHold = PARTNER_LOOK_MIN_HOLD; partnerLookUpTimer = 0; }
	    if (partnerLookDownTimer >= PARTNER_LOOK_DELAY) { partnerLookDownHold = PARTNER_LOOK_MIN_HOLD; partnerLookDownTimer = 0; }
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
	            spindashCharge = 0;
	        }
	    }
	    if (isSpindashing)
	    {
	        if (!followTarget.isSpindashing)
	            releasePartnerSpindash();
	        else
	        {
	            velocity.x = 0;
	            spindashCharge = Std.int(Math.min(spindashMaxCharge, spindashCharge + elapsed * 14));
	        }
	    }
	
	    var mirroringLook:Bool = (partnerLookUpHold > 0 || partnerLookDownHold > 0) && isOnGround;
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
	        var accelerationBlend:Float = 1 - Math.exp(-moveAcceleration * elapsed / Math.max(moveSpeed, 1));
	        velocity.x = FlxMath.lerp(velocity.x, chaseDir * (moveSpeed * 0.9), accelerationBlend);
	    }
	    else if (!isSpindashing)
	    {
	        if (velocity.x > 0) { velocity.x -= moveFriction * elapsed; if (velocity.x < 0) velocity.x = 0; }
	        else if (velocity.x < 0) { velocity.x += moveFriction * elapsed; if (velocity.x > 0) velocity.x = 0; }
	    }

	    var heightDiff:Float = y - followTarget.y;
	    var targetInAir:Bool = !followTarget.grounded && !followTarget.isTouching(FlxDirectionFlags.FLOOR);
	    if (isOnGround && partnerJumpCooldown <= 0 && !isSpindashing
	        && (targetInAir || heightDiff < -80)
	        && Math.abs(centerDiff) < 240 && heightDiff < 170 && heightDiff > -60)
	    {
	        velocity.y = -jumpSpeed * 0.95;
	        grounded = false;
	        isJumping = true;
	        hasJumped = true;
	        partnerJumpCooldown = 0.35;
	    }
	
	    updateMovementAnimation(partnerLookUpHold > 0, partnerLookDownHold > 0, false, followTarget.isBoosting);
	}
	
	private function releasePartnerSpindash():Void
	{
	    isSpindashing = false;
	    var launchSpeed:Float = 900 + (spindashCharge * 100);
	    var launchDir:Int = followTarget.flipX ? -1 : 1;
	    velocity.x = launchDir * launchSpeed;
	    spindashCharge = 0;
	}
}
