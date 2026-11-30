import CPerryGeometry
import Glibc
import PerryObjCInterop

// The actions in SpriteKit's archives (SpriteKitArchives.swift), which are of SpriteKit's private SKAction
// subclasses, each archiving what it does under keys of its own: a move's target and the axes it uses, whether it
// is relative, and so on. Each class here reads its own into an action. Every one has its duration (_duration)
// and timing mode (_timingMode), which it runs by and reports as linear, as SpriteKit's do read back; an action's
// speed is not archived. A reversed relative action archives the reversed change as its target.

/// What every archived action has.
private func decodeAction(_ action: SKAction, _ c: SKCoder, _ def: SKActionDef, duration: Double? = nil) {
    action.action.def = def
    action.action.duration = max(duration ?? c.double("_duration"), 0)
    action.action.curve = c.integer("_timingMode")
}

/// A flag archived as a Boolean or as a number.
private func flag(_ c: SKCoder, _ key: String) -> Bool { c.bool(key) || c.double(key) != 0 }

private func actions(_ c: SKCoder, _ key: String) -> [SKAction] {
    c.array(key).filter { $0.is(SKAction.self) }.map { $0.unsafeCast(to: SKAction.self) }
}

@ObjCClass("SKMove")
open class SKMove: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        let target = CGPoint(x: c.number("_posTarget.x"), y: c.number("_posTarget.y"))
        let useX = flag(c, "_useX"), useY = flag(c, "_useY")
        let def: SKActionDef
        if flag(c, "_isRelative") {
            def = .move(CGPoint(x: useX ? target.x : 0, y: useY ? target.y : 0), by: true)
        } else if useX && useY {
            def = .move(target, by: false)
        } else {
            def = .moveAxis(x: useX ? target.x : nil, y: useY ? target.y : nil)
        }
        decodeAction(self, c, def)
        return self
    }
}

@ObjCClass("SKRotate")
open class SKRotate: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        decodeAction(self, c, .rotate(c.number("_rotZ"), by: flag(c, "_isRelative")))
        return self
    }
}

@ObjCClass("SKScale")
open class SKScale: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        let x = c.number("_scaleTargetX", 1), y = c.number("_scaleTargetY", 1)
        let useX = flag(c, "_useX"), useY = flag(c, "_useY")
        let def: SKActionDef
        if flag(c, "_isTargetSizeBased") {
            def = .scaleToSize(c.size("_targetSize"))
        } else if flag(c, "_isRelative") {
            def = .scale(x: useX ? x : 1, y: useY ? y : 1, by: true)
        } else if useX && useY {
            def = .scale(x: x, y: y, by: false)
        } else {
            def = .scaleAxis(x: useX ? x : nil, y: useY ? y : nil)
        }
        decodeAction(self, c, def)
        return self
    }
}

@ObjCClass("SKFade")
open class SKFade: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        decodeAction(self, c, .fade(c.number("_alphaTarget"), by: flag(c, "_isRelative")))
        return self
    }
}

@ObjCClass("SKResize")
open class SKResize: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        let width = flag(c, "_useW") ? c.number("_sizeTarget.width") : nil
        let height = flag(c, "_useH") ? c.number("_sizeTarget.height") : nil
        decodeAction(self, c, .resize(width: width, height: height, by: flag(c, "_isRelative")))
        return self
    }
}

@ObjCClass("SKColorize")
open class SKColorize: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        let color = flag(c, "_isMixOnly") ? nil : c.color("_colorBlend")
        decodeAction(self, c, .colorize(color, blend: c.number("_colorMix")))
        return self
    }
}

@ObjCClass("SKSpeed")
open class SKSpeed: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        decodeAction(self, c, .speed(c.number("_speedTarget", 1), by: flag(c, "_isRelative")))
        return self
    }
}

@ObjCClass("SKWait")
open class SKWait: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        decodeAction(self, SKCoder(coder), .wait)
        return self
    }
}

@ObjCClass("SKHide")
open class SKHide: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        decodeAction(self, c, .hide(flag(c, "_hiddenValue")))
        return self
    }
}

@ObjCClass("SKRemove")
open class SKRemove: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        decodeAction(self, SKCoder(coder), .remove)
        return self
    }
}

/// A sound's, as long as its archive says: the length the sound had when it was saved.
@ObjCClass("SKPlaySound")
open class SKPlaySound: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        decodeAction(self, c, c.string("_fileName").map { .sound($0, wait: flag(c, "_wait")) } ?? .nothing)
        return self
    }
}

/// Textures in turn, or a texture at once (no time per frame).
@ObjCClass("SKAnimate")
open class SKAnimate: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        let textures = c.array("_textures").filter { $0.is(SKTexture.self) }.map { $0.unsafeCast(to: SKTexture.self) }
        let resize = flag(c, "_resize")
        if c.double("_timePerFrame") == 0, textures.count == 1 {
            decodeAction(self, c, .setTexture(textures[0], resize: resize))
        } else {
            decodeAction(self, c, .animate(textures, resize: resize, restore: flag(c, "_restore")))
        }
        return self
    }
}

@ObjCClass("SKSequence")
open class SKSequence: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        decodeAction(self, c, .sequence(actions(c, "_actions")))
        return self
    }
}

@ObjCClass("SKGroup")
open class SKGroup: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        decodeAction(self, c, .group(actions(c, "_actions")))
        return self
    }
}

@ObjCClass("SKRepeat")
open class SKRepeat: SKAction {
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let c = SKCoder(coder)
        guard let inner = c.object("_repeatedAction"), inner.is(SKAction.self) else {
            decodeAction(self, c, .nothing)
            return self
        }
        let action = inner.unsafeCast(to: SKAction.self)
        decodeAction(self, c, flag(c, "_forever") ? .forever(action) : .repeatCount(action, c.integer("_timesToRepeat")))
        return self
    }
}
