import CPerryGeometry
import PerryObjCInterop

@ObjCClass("PerryDraggingInfo")
final class DraggingInfo: NSObject {
    var destinationWindow: NSWindow?
    var source: NSObject?
    var pasteboard: NSPasteboard?
    var image: NSImage?
    var location = CGPoint.zero
    var imageLocation = CGPoint.zero
    var sequence = 0
    var sourceMask: UInt = 0

    @ObjCMethod("draggingDestinationWindow") func window() -> NSWindow? { destinationWindow }
    @ObjCMethod("draggingSource") func dragSource() -> NSObject? { source }
    @ObjCMethod("draggingPasteboard") func dragPasteboard() -> NSPasteboard? { pasteboard }
    @ObjCMethod("draggedImage") func draggedImage() -> NSImage? { image }
    @ObjCMethod("draggingLocation") func draggingLocation() -> CGPoint { location }
    @ObjCMethod("draggedImageLocation") func draggedImageLocation() -> CGPoint { imageLocation }
    @ObjCMethod("draggingSequenceNumber") func draggingSequenceNumber() -> Int { sequence }
    @ObjCMethod("draggingSourceOperationMask") func draggingSourceOperationMask() -> UInt { sourceMask }
}

extension NSView {
    func runLegacyDrag(_ image: NSImage?, from origin: CGPoint, offset: CGSize, event: NSEvent?,
                       pasteboard: NSPasteboard?, source: NSObject?) {
        guard let sourceWindow = window, let event, let pasteboard else { return }
        let info = DraggingInfo()
        info.source = source
        info.image = image
        info.pasteboard = pasteboard
        info.sequence = event.eventNumber
        info.sourceMask = dragSourceMask(source)
        let imageOrigin = convert(origin, to: nil)
        let imageOffset = CGPoint(x: imageOrigin.x - event.locationInWindow.x + offset.width,
                                  y: imageOrigin.y - event.locationInWindow.y + offset.height)
        var target: NSObject?
        var operation: UInt = 0
        var lastScreenPoint = sourceWindow.convertPoint(toScreen: event.locationInWindow)
        sendDragSource(source, "draggedImage:beganAt:", image, lastScreenPoint)
        let mouseMask = UInt(EventType.leftMouseDragged.mask | EventType.leftMouseUp.mask | EventType.keyDown.mask)
        while let next = sourceWindow.nextEvent(matching: mouseMask) {
            if next.type == .keyDown {
                if next.keyCode == 53 { break }
                continue
            }
            let destination = next.window ?? sourceWindow
            info.destinationWindow = destination
            info.location = next.locationInWindow
            info.imageLocation = CGPoint(x: info.location.x + imageOffset.x, y: info.location.y + imageOffset.y)
            lastScreenPoint = destination.convertPoint(toScreen: info.location)
            let current = dropTarget(in: destination, at: info.location, for: pasteboard)
            if current?.objcObject != target?.objcObject {
                sendDragTarget(target, "draggingExited:", info)
                target = current
                operation = dragOperation(target, "draggingEntered:", info) ?? 0
            } else if let updated = dragOperation(target, "draggingUpdated:", info) {
                operation = updated
            }
            operation &= info.sourceMask
            if next.type == .leftMouseUp {
                if operation != 0, let target, finishDrop(on: target, info) {
                    sendDragEnded(source, image, lastScreenPoint, operation)
                    return
                }
                break
            }
            sendDragSource(source, "draggedImage:movedTo:", image, lastScreenPoint)
        }
        sendDragTarget(target, "draggingExited:", info)
        sendDragEnded(source, image, lastScreenPoint, 0)
    }

    private func dropTarget(in window: NSWindow, at point: CGPoint, for pasteboard: NSPasteboard) -> NSObject? {
        var view = window.viewAt(point)
        while let candidate = view {
            if candidate.responds(to: "draggingEntered:"), pasteboard.availableType(from: candidate.draggedTypes) != nil {
                return candidate
            }
            view = candidate.superview
        }
        if window.responds(to: "draggingEntered:"), pasteboard.availableType(from: window.registeredDraggedTypes()) != nil {
            return window
        }
        return nil
    }

    private func finishDrop(on target: NSObject, _ info: DraggingInfo) -> Bool {
        if target.responds(to: "prepareForDragOperation:"),
           !Send.bool(target.objcObject, "prepareForDragOperation:", info.objcObject) { return false }
        guard target.responds(to: "performDragOperation:"),
              Send.bool(target.objcObject, "performDragOperation:", info.objcObject) else { return false }
        sendDragTarget(target, "concludeDragOperation:", info)
        return true
    }

    private func dragSourceMask(_ source: NSObject?) -> UInt {
        let selector = "draggingSourceOperationMaskForLocal:"
        guard let source, source.responds(to: selector) else { return UInt.max }
        typealias Call = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Bool) -> UInt
        return unsafeBitCast(ObjCRuntime.msgSend, to: Call.self)(source.objcObject, ObjCRuntime.selector(selector), true)
    }

    private func dragOperation(_ target: NSObject?, _ selector: String, _ info: DraggingInfo) -> UInt? {
        guard let target, target.responds(to: selector) else { return nil }
        typealias Call = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer) -> UInt
        return unsafeBitCast(ObjCRuntime.msgSend, to: Call.self)(target.objcObject, ObjCRuntime.selector(selector), info.objcObject)
    }

    private func sendDragTarget(_ target: NSObject?, _ selector: String, _ info: DraggingInfo) {
        if let target, target.responds(to: selector) { Send.void(target.objcObject, selector, info.objcObject) }
    }

    private func sendDragSource(_ source: NSObject?, _ selector: String, _ image: NSImage?, _ point: CGPoint) {
        guard let source, source.responds(to: selector) else { return }
        typealias Call = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, CGPoint) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Call.self)(source.objcObject, ObjCRuntime.selector(selector), image?.objcObject, point)
    }

    private func sendDragEnded(_ source: NSObject?, _ image: NSImage?, _ point: CGPoint, _ operation: UInt) {
        let selector = "draggedImage:endedAt:operation:"
        guard let source, source.responds(to: selector) else { return }
        typealias Call = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, CGPoint, UInt) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Call.self)(source.objcObject, ObjCRuntime.selector(selector),
                                                        image?.objcObject, point, operation)
    }
}
