// SpriteKit's archives, as Xcode's scene editor saves them (.sks), and a texture atlas as Xcode compiles one: scenes
// and their nodes, sprites, labels, cameras,
// emitters and tile maps; physics bodies, the physics world and its joints; the actions nodes run, by key and not; an
// action library; reference nodes; and a custom scene class, whose -initWithCoder: runs. Each is read with
// +nodeWithFileNamed: (or +actionNamed:) and printed through SpriteKit's public API.
//
// The archives are written by Apple's SpriteKit (Scripts/make-diorama-archives.swift); what they cover follows
// swift-sprite's scene archive fixtures (github.com/PureSwift/swift-sprite, MIT).

#import <SpriteKit/SpriteKit.h>
#include <stdio.h>

static void say(NSString *line) {
    printf("%s\n", line.UTF8String);
    fflush(stdout);
}

static NSString *number(CGFloat value) {
    // No negative zero.
    if (fabs(value) < 0.0005) value = 0;
    return [NSString stringWithFormat:@"%.3f", value];
}

static NSString *point(CGPoint p) { return [NSString stringWithFormat:@"(%@, %@)", number(p.x), number(p.y)]; }
static NSString *size(CGSize s) { return [NSString stringWithFormat:@"%@x%@", number(s.width), number(s.height)]; }
static NSString *vector(CGVector v) { return [NSString stringWithFormat:@"(%@, %@)", number(v.dx), number(v.dy)]; }
static NSString *rect(CGRect r) { return [NSString stringWithFormat:@"%@ %@", point(r.origin), size(r.size)]; }

static NSString *color(SKColor *color) {
    if (!color) return @"none";
    CGFloat r = 0, g = 0, b = 0, a = 0;
#if TARGET_OS_OSX
    color = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
#endif
    [color getRed:&r green:&g blue:&b alpha:&a];
    return [NSString stringWithFormat:@"rgba(%@, %@, %@, %@)", number(r), number(g), number(b), number(a)];
}

static NSString *texture(SKTexture *texture) {
    if (!texture) return @"none";
    return [NSString stringWithFormat:@"texture %@ rect %@ filtering %ld", size(texture.size), rect(texture.textureRect),
                                      (long)texture.filteringMode];
}

static void action(NSString *indent, NSString *key, SKAction *action) {
    say([NSString stringWithFormat:@"%@action%@ duration %@ timing %ld speed %@ reversed %@", indent,
                                   key ? [@" " stringByAppendingString:key] : @"", number(action.duration),
                                   (long)action.timingMode, number(action.speed), number(action.reversedAction.duration)]);
}

static void body(NSString *indent, SKPhysicsBody *body) {
    if (!body) return;
    say([NSString stringWithFormat:@"%@body area %@ mass %@ density %@ friction %@ restitution %@ damping %@ %@", indent,
                                   number(body.area), number(body.mass), number(body.density), number(body.friction),
                                   number(body.restitution), number(body.linearDamping), number(body.angularDamping)]);
    say([NSString stringWithFormat:@"%@  velocity %@ spin %@ dynamic %d gravity %d rotation %d pinned %d precise %d resting %d",
                                   indent, vector(body.velocity), number(body.angularVelocity), body.dynamic,
                                   body.affectedByGravity, body.allowsRotation, body.pinned, body.usesPreciseCollisionDetection,
                                   body.resting]);
    say([NSString stringWithFormat:@"%@  masks category %08x collision %08x contact %08x field %08x", indent,
                                   body.categoryBitMask, body.collisionBitMask, body.contactTestBitMask, body.fieldBitMask]);
}

static void keyframes(NSString *indent, NSString *name, SKKeyframeSequence *sequence) {
    if (!sequence) return;
    NSMutableString *line = [NSMutableString stringWithFormat:@"%@%@ %lu keyframes, interpolation %ld repeat %ld:", indent, name,
                                                              (unsigned long)sequence.count, (long)sequence.interpolationMode,
                                                              (long)sequence.repeatMode];
    for (NSUInteger i = 0; i < sequence.count; i++) {
        id value = [sequence getKeyframeValueForIndex:i];
        NSString *shown = [value isKindOfClass:SKColor.class] ? color(value) : number([value doubleValue]);
        [line appendFormat:@" %@ at %@", shown, number([sequence getKeyframeTimeForIndex:i])];
    }
    say(line);
}

static void emitter(NSString *indent, SKEmitterNode *e) {
    say([NSString stringWithFormat:@"%@emitter %@ birth %@ count %lu life %@~%@ position %@~%@ angle %@~%@ speed %@~%@", indent,
                                   texture(e.particleTexture), number(e.particleBirthRate), (unsigned long)e.numParticlesToEmit,
                                   number(e.particleLifetime), number(e.particleLifetimeRange), point(e.particlePosition),
                                   vector(e.particlePositionRange), number(e.emissionAngle), number(e.emissionAngleRange),
                                   number(e.particleSpeed), number(e.particleSpeedRange)]);
    say([NSString stringWithFormat:@"%@  acceleration (%@, %@) rotation %@~%@ %@ scale %@~%@ %@ alpha %@~%@ %@ size %@ z %@", indent,
                                   number(e.xAcceleration), number(e.yAcceleration), number(e.particleRotation),
                                   number(e.particleRotationRange), number(e.particleRotationSpeed), number(e.particleScale),
                                   number(e.particleScaleRange), number(e.particleScaleSpeed), number(e.particleAlpha),
                                   number(e.particleAlphaRange), number(e.particleAlphaSpeed), size(e.particleSize),
                                   number(e.particleZPosition)]);
    say([NSString stringWithFormat:@"%@  color %@ blend %@ mode %ld target %@", indent, color(e.particleColor),
                                   number(e.particleColorBlendFactor), (long)e.particleBlendMode, e.targetNode.name ?: @"none"]);
    keyframes([indent stringByAppendingString:@"  "], @"colors", e.particleColorSequence);
    keyframes([indent stringByAppendingString:@"  "], @"alphas", e.particleAlphaSequence);
    keyframes([indent stringByAppendingString:@"  "], @"scales", e.particleScaleSequence);
}

static void tileMap(NSString *indent, SKTileMapNode *map) {
    SKTileSet *set = map.tileSet;
    say([NSString stringWithFormat:@"%@tile map %lux%lu of %@ anchor %@ color %@ blend %@ mode %ld", indent,
                                   (unsigned long)map.numberOfColumns, (unsigned long)map.numberOfRows, size(map.tileSize),
                                   point(map.anchorPoint), color(map.color), number(map.colorBlendFactor), (long)map.blendMode]);
    say([NSString stringWithFormat:@"%@  tile set %@ type %ld default %@", indent, set.name, (long)set.type, size(set.defaultTileSize)]);
    for (SKTileGroup *group in set.tileGroups) {
        say([NSString stringWithFormat:@"%@  group %@, %lu rules", indent, group.name, (unsigned long)group.rules.count]);
        for (SKTileGroupRule *rule in group.rules) {
            for (SKTileDefinition *definition in rule.tileDefinitions) {
                say([NSString stringWithFormat:@"%@    tile %@ %@, %lu textures every %@, weight %lu", indent, definition.name,
                                               size(definition.size), (unsigned long)definition.textures.count,
                                               number(definition.timePerFrame), (unsigned long)definition.placementWeight]);
                for (SKTexture *frame in definition.textures)
                    say([NSString stringWithFormat:@"%@      %@", indent, texture(frame)]);
            }
        }
    }
    for (NSUInteger row = map.numberOfRows; row-- > 0;) {
        NSMutableString *line = [NSMutableString stringWithFormat:@"%@  row %lu:", indent, (unsigned long)row];
        for (NSUInteger column = 0; column < map.numberOfColumns; column++) {
            SKTileGroup *group = [map tileGroupAtColumn:column row:row];
            SKTileDefinition *definition = [map tileDefinitionAtColumn:column row:row];
            [line appendFormat:@" %@/%@", group.name ?: @"-", definition.name ?: @"-"];
        }
        say(line);
    }
    CGPoint center = [map centerOfTileAtColumn:2 row:1];
    say([NSString stringWithFormat:@"%@  tile 2,1 at %@, which is in column %lu row %lu", indent, point(center),
                                   (unsigned long)[map tileColumnIndexFromPosition:center],
                                   (unsigned long)[map tileRowIndexFromPosition:center]]);
}

static void node(NSString *indent, SKNode *n) {
    say([NSString stringWithFormat:@"%@%@ \"%@\" at %@ rotation %@ scale %@,%@ alpha %@ z %@ speed %@%@%@", indent,
                                   NSStringFromClass(n.class), n.name ?: @"", point(n.position), number(n.zRotation),
                                   number(n.xScale), number(n.yScale), number(n.alpha), number(n.zPosition), number(n.speed),
                                   n.hidden ? @" hidden" : @"", n.paused ? @" paused" : @""]);
    NSString *inner = [indent stringByAppendingString:@"  "];
    if ([n isKindOfClass:SKScene.class]) {
        SKScene *scene = (SKScene *)n;
        say([NSString stringWithFormat:@"%@scene %@ anchor %@ mode %ld background %@ camera %@", inner, size(scene.size),
                                       point(scene.anchorPoint), (long)scene.scaleMode, color(scene.backgroundColor),
                                       scene.camera.name ?: @"none"]);
        SKPhysicsWorld *world = scene.physicsWorld;
        say([NSString stringWithFormat:@"%@world gravity %@ speed %@", inner, vector(world.gravity), number(world.speed)]);
    }
    if ([n isKindOfClass:SKSpriteNode.class]) {
        SKSpriteNode *sprite = (SKSpriteNode *)n;
        say([NSString stringWithFormat:@"%@sprite %@ anchor %@ color %@ blend %@ mode %ld center %@ %@", inner, size(sprite.size),
                                       point(sprite.anchorPoint), color(sprite.color), number(sprite.colorBlendFactor),
                                       (long)sprite.blendMode, rect(sprite.centerRect), texture(sprite.texture)]);
    }
    if ([n isKindOfClass:SKLabelNode.class]) {
        SKLabelNode *label = (SKLabelNode *)n;
        say([NSString stringWithFormat:@"%@label \"%@\" font %@ %@ color %@ align %ld,%ld lines %ld width %@", inner, label.text,
                                       label.fontName, number(label.fontSize), color(label.fontColor),
                                       (long)label.horizontalAlignmentMode, (long)label.verticalAlignmentMode,
                                       (long)label.numberOfLines, number(label.preferredMaxLayoutWidth)]);
    }
    if ([n isKindOfClass:SKCameraNode.class]) say([inner stringByAppendingString:@"camera"]);
    if ([n isKindOfClass:SKEmitterNode.class]) emitter(inner, (SKEmitterNode *)n);
    if ([n isKindOfClass:SKTileMapNode.class]) tileMap(inner, (SKTileMapNode *)n);
    body(inner, n.physicsBody);
    if (n.hasActions) {
        for (NSString *key in @[ @"moveTo", @"blink", @"pulse", @"fade" ]) {
            SKAction *keyed = [n actionForKey:key];
            if (keyed) action(inner, key, keyed);
        }
    }
    for (SKNode *child in n.children) node(inner, child);
}

/// The scene's joints, through the bodies they join: each from its first body.
static void joints(SKScene *scene) {
    NSMutableArray<SKPhysicsJoint *> *found = [NSMutableArray array];
    [scene enumerateChildNodesWithName:@"//*" usingBlock:^(SKNode *child, BOOL *stop) {
        for (SKPhysicsJoint *joint in child.physicsBody.joints)
            if (joint.bodyA == child.physicsBody) [found addObject:joint];
    }];
    for (SKPhysicsJoint *joint in found) {
        NSString *kind = [joint isKindOfClass:SKPhysicsJointPin.class] ? @"pin" : @"other";
        NSMutableString *line = [NSMutableString stringWithFormat:@"  joint %@ from %@ to %@", kind, joint.bodyA.node.name,
                                                                  joint.bodyB.node.name];
        if ([joint isKindOfClass:SKPhysicsJointPin.class]) {
            SKPhysicsJointPin *pin = (SKPhysicsJointPin *)joint;
            [line appendFormat:@" limits %d %@..%@ friction %@", pin.shouldEnableLimits, number(pin.lowerAngleLimit),
                               number(pin.upperAngleLimit), number(pin.frictionTorque)];
        }
        say(line);
    }
}

// MARK: - A custom scene and sprite

@interface DioramaScene : SKScene
@end

@implementation DioramaScene
- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];
    say([NSString stringWithFormat:@"DioramaScene -initWithCoder: \"%@\" with %lu children", self.name,
                                   (unsigned long)self.children.count]);
    return self;
}
@end

@interface DioramaSprite : SKSpriteNode
@end

@implementation DioramaSprite
- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];
    say([NSString stringWithFormat:@"DioramaSprite -initWithCoder: \"%@\" %@", self.name, size(self.size)]);
    return self;
}
@end

// MARK: -

int main(void) {
    @autoreleasepool {
        for (NSString *name in @[ @"Stage", @"Physics", @"Fireworks", @"Yard", @"Prop" ]) {
            say([NSString stringWithFormat:@"%@.sks", name]);
            SKNode *loaded = [SKNode nodeWithFileNamed:name];
            if (!loaded) { say(@"  nothing"); continue; }
            node(@"  ", loaded);
            if ([loaded isKindOfClass:SKScene.class]) joints((SKScene *)loaded);
        }

        // Actions: every node's keyed actions above; here the actions archived without keys, by what each does.
        say(@"Actions.sks");
        SKScene *actions = (SKScene *)[SKNode nodeWithFileNamed:@"Actions"];
        say([NSString stringWithFormat:@"  %@ with %lu nodes", NSStringFromClass(actions.class), (unsigned long)actions.children.count]);
        for (SKNode *child in actions.children) {
            NSMutableString *line = [NSMutableString stringWithFormat:@"  %@ actions %d", child.name, child.hasActions];
            for (NSString *key in @[ @"moveTo", @"blink", @"pulse", @"fade" ]) {
                SKAction *keyed = [child actionForKey:key];
                if (keyed) [line appendFormat:@" %@ %@ timing %ld speed %@", key, number(keyed.duration), (long)keyed.timingMode,
                                              number(keyed.speed)];
            }
            say(line);
        }

        say(@"Sparks.sks");
        SKEmitterNode *sparks = (SKEmitterNode *)[SKNode nodeWithFileNamed:@"Sparks"];
        node(@"  ", sparks);
        SKEmitterNode *copy = [sparks copy];
        say([NSString stringWithFormat:@"  copy %@ birth %@ colors %lu", NSStringFromClass(copy.class), number(copy.particleBirthRate),
                                       (unsigned long)copy.particleColorSequence.count]);

        say(@"Island.sks");
        node(@"  ", [SKNode nodeWithFileNamed:@"Island"]);

        say(@"Custom.sks");
        SKNode *custom = [DioramaScene nodeWithFileNamed:@"Custom"];
        node(@"  ", custom);
        say([NSString stringWithFormat:@"  as a DioramaScene %d", [custom isKindOfClass:DioramaScene.class]]);

        say(@"Library.sks");
        // A sound's action is as long as its sound once that is read, which SpriteKit does only on reversing it.
        SKAction *pulse = [SKAction actionNamed:@"Pulse"];
        if (pulse) action(@"  ", @"Pulse", pulse);
        SKAction *chime = [SKAction actionNamed:@"Chime"];
        say([NSString stringWithFormat:@"  Chime %@", chime ? number(chime.duration) : @"none"]);
        say([NSString stringWithFormat:@"  Missing %@", [SKAction actionNamed:@"Missing"] ? @"something" : @"none"]);
        // A texture atlas Xcode compiled: its pages' parts, by name.
        say(@"Sprites.atlasc");
        SKTextureAtlas *atlas = [SKTextureAtlas atlasNamed:@"Sprites"];
        for (NSString *name in [atlas.textureNames sortedArrayUsingSelector:@selector(compare:)])
            say([NSString stringWithFormat:@"  %@ %@", name, texture([atlas textureNamed:name])]);
        say([NSString stringWithFormat:@"  wide.png %@", texture([atlas textureNamed:@"wide.png"])]);

        say(@"Missing.sks");
        say([NSString stringWithFormat:@"  %@", [SKNode nodeWithFileNamed:@"Missing"] ? @"something" : @"nothing"]);
    }
    return 0;
}
