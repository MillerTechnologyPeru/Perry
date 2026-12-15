// SpriteKit's physics, keyframes and timing curves: what bodies weigh, what falls, hangs, swings and collides, who is
// told of it, what is found where, and how actions ease. Each scene runs until it has settled, so that what it prints
// doesn't depend on the frames it ran: by SKRenderer where there is one, and by an SKView's own frames otherwise.

#import <Metal/Metal.h>
#import <SpriteKit/SpriteKit.h>
#import <UIKit/UIKit.h>
#include <stdio.h>

static void say(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void say(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    printf("%s\n", line.UTF8String);
    fflush(stdout);
}

/// To the nearest `step`, without a negative zero.
static double near(double value, double step) { return round(value / step) * step + 0.0; }
static NSString *place(CGPoint p, double step) { return [NSString stringWithFormat:@"(%g, %g)", near(p.x, step), near(p.y, step)]; }

@interface World : SKScene <SKPhysicsContactDelegate>
@property int begins, ends;
@property (copy) void (^eachFrame)(World *world, NSTimeInterval elapsed);
@property NSTimeInterval last;
/// How long it has run.
@property NSTimeInterval gone;
@end

@implementation World
- (void)didBeginContact:(SKPhysicsContact *)contact { self.begins++; }
- (void)didEndContact:(SKPhysicsContact *)contact { self.ends++; }
- (void)update:(NSTimeInterval)now {
    NSTimeInterval elapsed = self.last ? now - self.last : 0;
    if (self.eachFrame) self.eachFrame(self, elapsed);
    // A view that is kept waiting runs at most a tenth of a second in a frame.
    self.gone += MIN(elapsed, 0.1);
    self.last = now;
}
@end

static World *world(BOOL gravity) {
    World *scene = [World sceneWithSize:CGSizeMake(400, 400)];
    scene.physicsWorld.contactDelegate = scene;
    if (!gravity) scene.physicsWorld.gravity = CGVectorMake(0, 0);
    return scene;
}

static SKNode *add(SKNode *parent, CGPoint position, SKPhysicsBody *body) {
    SKNode *node = [SKNode node];
    node.position = position;
    node.physicsBody = body;
    [parent addChild:node];
    return node;
}

static void run(World *scene, NSTimeInterval seconds) {
    Class renderers = NSClassFromString(@"SKRenderer");
    if (renderers) {
        // Its first frame is as long as the time it is given.
        NSTimeInterval now = 0;
        SKRenderer *renderer = [renderers rendererWithDevice:MTLCreateSystemDefaultDevice()];
        renderer.scene = scene;
        for (int i = 0; i <= seconds * 60; i++) [renderer updateAtTime:now += 1.0 / 60];
        renderer.scene = nil;
        return;
    }
    SKView *view = [[SKView alloc] initWithFrame:CGRectMake(0, 0, 400, 400)];
    [view presentScene:scene];
    while (scene.gone < seconds) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    [view presentScene:nil];
}

static void weigh(NSString *name, SKPhysicsBody *body) {
    say(@"  %@ mass %.5f density %.3f area %.5f dynamic %d", name, body.mass, body.density, body.area, body.dynamic);
}

int main(void) {
    @autoreleasepool {
        say(@"weights");
        SKPhysicsBody *circle = [SKPhysicsBody bodyWithCircleOfRadius:15];
        weigh(@"circle", circle);
        circle.density = 3;
        weigh(@"denser", circle);
        circle.mass = 0.5;
        weigh(@"heavier", circle);
        weigh(@"box", [SKPhysicsBody bodyWithRectangleOfSize:CGSizeMake(30, 60)]);
        CGMutablePathRef triangle = CGPathCreateMutable();
        CGPathMoveToPoint(triangle, NULL, 0, 0);
        CGPathAddLineToPoint(triangle, NULL, 60, 0);
        CGPathAddLineToPoint(triangle, NULL, 0, 60);
        CGPathCloseSubpath(triangle);
        weigh(@"triangle", [SKPhysicsBody bodyWithPolygonFromPath:triangle]);
        CGPathRelease(triangle);
        weigh(@"pair", [SKPhysicsBody bodyWithBodies:@[
            [SKPhysicsBody bodyWithCircleOfRadius:10 center:CGPointMake(-50, 0)], [SKPhysicsBody bodyWithCircleOfRadius:10 center:CGPointMake(50, 0)]
        ]]);

        weigh(@"edge", [SKPhysicsBody bodyWithEdgeFromPoint:CGPointZero toPoint:CGPointMake(10, 0)]);

        say(@"impulses");
        SKPhysicsBody *pushed = [SKPhysicsBody bodyWithRectangleOfSize:CGSizeMake(30, 30)];
        World *scene = world(NO);
        SKNode *node = add(scene, CGPointMake(200, 200), pushed);
        pushed.linearDamping = 0;
        [pushed applyImpulse:CGVectorMake(0.02, 0.012)];
        run(scene, 0.1);
        say(@"  velocity (%g, %g)", near(pushed.velocity.dx, 0.1), near(pushed.velocity.dy, 0.1));
        __block double pushing = 0;
        pushed.velocity = CGVectorMake(0, 0);
        scene = world(NO);
        [node removeFromParent];
        [scene addChild:node];
        scene.eachFrame = ^(World *world, NSTimeInterval elapsed) {
            [pushed applyForce:CGVectorMake(4, 0)];
            pushing += MIN(elapsed, 0.1);
        };
        run(scene, 1);
        say(@"  a force of one pushes a kilogram %g points a second, each second", near(pushed.velocity.dx / pushing * pushed.mass / 4, 0.5));
        pushed.angularDamping = 0;
        [pushed applyAngularImpulse:0.001];
        say(@"  turning %g", near(pushed.angularVelocity, 0.01));
        pushed.angularVelocity = 0;
        [pushed applyImpulse:CGVectorMake(0.02, 0) atPoint:CGPointMake(node.position.x, node.position.y + 15)];
        say(@"  pushed off its centre, turning %g", near(pushed.angularVelocity, 0.01));

        say(@"falling");
        scene = world(YES);
        SKNode *floor = add(scene, CGPointMake(200, -20), [SKPhysicsBody bodyWithRectangleOfSize:CGSizeMake(400, 40)]);
        floor.physicsBody.dynamic = NO;
        floor.physicsBody.restitution = 0;
        SKPhysicsBody *(^square)(void) = ^{
            SKPhysicsBody *body = [SKPhysicsBody bodyWithRectangleOfSize:CGSizeMake(40, 40)];
            body.restitution = 0;
            return body;
        };
        SKNode *box = add(scene, CGPointMake(50, 80), square()), *grown = add(scene, CGPointMake(150, 80), square());
        box.physicsBody.contactTestBitMask = 1;
        // A body grows with its node from when it was given to it.
        grown.scale = 2;
        SKNode *large = [SKNode node];
        large.scale = 2;
        large.position = CGPointMake(300, 80);
        large.physicsBody = square();
        [scene addChild:large];
        run(scene, 3);
        // SpriteKit's resting bodies sink or hover by up to a point.
        say(@"  box at %@ contacts %d ended %d touching %lu", place(box.position, 5), scene.begins, scene.ends,
            (unsigned long)box.physicsBody.allContactedBodies.count);
        say(@"  grown at %@", place(grown.position, 5));
        weigh(@"grown", grown.physicsBody);
        say(@"  already large at %@", place(large.position, 5));
        weigh(@"already large", large.physicsBody);

        say(@"one-sided masks");
        scene = world(NO);
        SKNode *mover = add(scene, CGPointMake(100, 200), [SKPhysicsBody bodyWithCircleOfRadius:10]);
        SKNode *target = add(scene, CGPointMake(200, 200), [SKPhysicsBody bodyWithCircleOfRadius:10]);
        mover.physicsBody.categoryBitMask = 1;
        mover.physicsBody.collisionBitMask = 0;
        mover.physicsBody.contactTestBitMask = 2;
        target.physicsBody.categoryBitMask = 2;
        target.physicsBody.collisionBitMask = 1;
        mover.physicsBody.linearDamping = target.physicsBody.linearDamping = 0;
        mover.physicsBody.velocity = CGVectorMake(200, 0);
        run(scene, 1);
        say(@"  mover still at %g, target moved %d, contacts %d", near(mover.physicsBody.velocity.dx, 1), target.position.x > 210, scene.begins);

        say(@"joints");
        scene = world(YES);
        SKPhysicsBody *(^ball)(void) = ^{
            SKPhysicsBody *body = [SKPhysicsBody bodyWithCircleOfRadius:10];
            body.linearDamping = body.angularDamping = 4;
            body.collisionBitMask = 0;
            return body;
        };
        SKNode *(^hook)(CGFloat) = ^(CGFloat x) {
            SKNode *made = add(scene, CGPointMake(x, 300), ball());
            made.physicsBody.dynamic = NO;
            return made;
        };
        SKNode *pinned = hook(50), *bob = add(scene, CGPointMake(90, 300), ball());
        SKPhysicsJointPin *pin = [SKPhysicsJointPin jointWithBodyA:pinned.physicsBody bodyB:bob.physicsBody anchor:CGPointMake(50, 300)];
        [scene.physicsWorld addJoint:pin];
        SKNode *stop = hook(130), *held = add(scene, CGPointMake(170, 300), ball());
        SKPhysicsJointPin *limited = [SKPhysicsJointPin jointWithBodyA:stop.physicsBody bodyB:held.physicsBody anchor:CGPointMake(130, 300)];
        limited.shouldEnableLimits = YES;
        limited.lowerAngleLimit = -M_PI / 6;
        limited.upperAngleLimit = M_PI / 6;
        [scene.physicsWorld addJoint:limited];
        SKNode *top = hook(210), *roped = add(scene, CGPointMake(210, 280), ball());
        SKPhysicsJointLimit *rope = [SKPhysicsJointLimit jointWithBodyA:top.physicsBody bodyB:roped.physicsBody anchorA:CGPointMake(210, 300)
                                                                anchorB:CGPointMake(210, 280)];
        rope.maxLength = 70;
        [scene.physicsWorld addJoint:rope];
        SKNode *sprung = hook(260), *weight = add(scene, CGPointMake(260, 250), ball());
        SKPhysicsJointSpring *spring = [SKPhysicsJointSpring jointWithBodyA:sprung.physicsBody bodyB:weight.physicsBody
                                                                    anchorA:CGPointMake(260, 300) anchorB:CGPointMake(260, 250)];
        spring.frequency = 2;
        spring.damping = 0.5;
        [scene.physicsWorld addJoint:spring];
        SKNode *rail = hook(310), *slider = add(scene, CGPointMake(310, 300), ball());
        SKPhysicsJointSliding *sliding = [SKPhysicsJointSliding jointWithBodyA:rail.physicsBody bodyB:slider.physicsBody anchor:CGPointMake(310, 300)
                                                                          axis:CGVectorMake(0, 1)];
        sliding.shouldEnableLimits = YES;
        sliding.lowerDistanceLimit = -40;
        sliding.upperDistanceLimit = 40;
        [scene.physicsWorld addJoint:sliding];
        SKNode *wall = hook(360), *welded = add(scene, CGPointMake(380, 300), ball());
        [scene.physicsWorld addJoint:[SKPhysicsJointFixed jointWithBodyA:wall.physicsBody bodyB:welded.physicsBody anchor:CGPointMake(360, 300)]];
        __block double pulled = 0;
        __block int frames = 0;
        scene.eachFrame = ^(World *world, NSTimeInterval elapsed) {
            if (world.gone < 4) return;
            pulled += fabs(pin.reactionForce.dy);
            frames++;
        };
        run(scene, 6);
        say(@"  pin %@ pulled %g of its weight", place(bob.position, 1), near(120 * pulled / frames / (bob.physicsBody.mass * 9.8), 0.5));
        say(@"  limited pin %@", place(held.position, 1));
        say(@"  rope %@", place(roped.position, 1));
        say(@"  spring %@", place(weight.position, 2));
        say(@"  slider %@", place(slider.position, 1));
        say(@"  weld %@", place(welded.position, 1));

        say(@"pinned to the scene");
        scene = world(YES);
        SKNode *wheel = add(scene, CGPointMake(200, 200), [SKPhysicsBody bodyWithCircleOfRadius:20]);
        wheel.physicsBody.pinned = YES;
        wheel.physicsBody.angularDamping = 0;
        wheel.physicsBody.angularVelocity = 2;
        run(scene, 1);
        say(@"  at %@ turning %g", place(wheel.position, 1), near(wheel.physicsBody.angularVelocity, 0.1));

        say(@"finding");
        scene = world(NO);
        SKNode *loop = add(scene, CGPointZero, [SKPhysicsBody bodyWithEdgeLoopFromRect:CGRectMake(0, 0, 400, 400)]);
        SKNode *disc = add(scene, CGPointMake(200, 200), [SKPhysicsBody bodyWithCircleOfRadius:20]);
        loop.name = @"loop";
        disc.name = @"disc";
        run(scene, 0.1);
        SKPhysicsWorld *physics = scene.physicsWorld;
        say(@"  at the disc %@, beside it %@", [physics bodyAtPoint:CGPointMake(205, 205)].node.name, [physics bodyAtPoint:CGPointMake(250, 250)].node.name);
        say(@"  in the loop %@, across it %@", [physics bodyInRect:CGRectMake(50, 50, 10, 10)].node.name,
            [physics bodyInRect:CGRectMake(-5, 50, 10, 10)].node.name);
        say(@"  along a ray %@", [physics bodyAlongRayStart:CGPointMake(100, 200) end:CGPointMake(300, 200)].node.name);
        [physics enumerateBodiesAlongRayStart:CGPointMake(100, 200) end:CGPointMake(300, 200)
                                   usingBlock:^(SKPhysicsBody *body, CGPoint met, CGVector normal, BOOL *stop) {
            say(@"  ray met %@ at %@ normal (%g, %g)", body.node.name, place(met, 1), near(normal.dx, 0.1), near(normal.dy, 0.1));
        }];

        say(@"keyframes");
        for (NSNumber *mode in @[ @(SKInterpolationModeLinear), @(SKInterpolationModeSpline), @(SKInterpolationModeStep) ]) {
            SKKeyframeSequence *sequence = [[SKKeyframeSequence alloc] initWithKeyframeValues:@[ @0, @10, @4, @8 ] times:@[ @0, @0.25, @0.5, @1 ]];
            sequence.interpolationMode = mode.integerValue;
            NSMutableString *line = [NSMutableString stringWithFormat:@"  mode %@:", mode];
            for (double t = -0.125; t < 1.2; t += 0.125) [line appendFormat:@" %.3f", [[sequence sampleAtTime:t] doubleValue] + 0.0];
            sequence.repeatMode = SKRepeatModeLoop;
            [line appendFormat:@" looping %.3f", [[sequence sampleAtTime:1.125] doubleValue]];
            say(@"%@", line);
        }

        say(@"timing");
        NSArray *names = @[ @"linear", @"ease in", @"ease out", @"ease in and out" ];
        for (NSInteger mode = 0; mode < 4; mode++) {
            scene = world(NO);
            SKNode *eased = add(scene, CGPointZero, nil), *plain = add(scene, CGPointZero, nil);
            SKAction *move = [SKAction moveToX:1000 duration:1];
            [plain runAction:move];
            SKAction *curved = [SKAction moveToX:1000 duration:1];
            curved.timingMode = mode;
            [eased runAction:curved];
            __block double worst = 0;
            __block int seen = 0;
            scene.eachFrame = ^(World *world, NSTimeInterval elapsed) {
                double t = plain.position.x / 1000, u = 1 - t;
                if (t <= 0 || t >= 1) return;
                double expected = mode == 0 ? t : mode == 1 ? t * t * (2 - t) : mode == 2 ? 1 - u * u * (2 - u) : t * t * (3 - 2 * t);
                worst = MAX(worst, fabs(eased.position.x / 1000 - expected));
                seen++;
            };
            run(scene, 1.2);
            say(@"  %@ seen %d as expected %d", names[mode], seen > 10, worst < 0.002);
        }
    }
    return 0;
}
