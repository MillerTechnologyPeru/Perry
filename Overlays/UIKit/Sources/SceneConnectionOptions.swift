// UIKit's typed connection options are separate from the URL contexts
// and user activities carried by a scene's Objective-C options object.

@available(iOS 13.0, tvOS 13.0, *)
@available(watchOS, unavailable)
public protocol UISceneConnectionOptionDefinition {
    associatedtype Payload: Codable
    associatedtype SceneType: UIScene
    associatedtype SceneDelegate
    associatedtype SceneDelegateMethod

    static var sceneDelegateMethod: (SceneDelegate) -> SceneDelegateMethod { get }
    static func invokeSceneDelegate(_ method: SceneDelegateMethod, scene: SceneType, payload: Payload)
    static func didFinishHandling(payload: Payload, for scene: SceneType)
    static func didFailHandling(error: any Error, sceneSession: UISceneSession, payload: Payload?)
}

@available(iOS 13.0, tvOS 13.0, *)
@available(watchOS, unavailable)
extension UISceneConnectionOptionDefinition {
    public static func didFinishHandling(payload: Payload, for scene: SceneType) {}
    public static func didFailHandling(error: any Error, sceneSession: UISceneSession, payload: Payload?) {}
}

@available(iOS 13.0, tvOS 13.0, *)
@available(watchOS, unavailable)
extension UISceneConnectionOptionDefinition where SceneDelegateMethod == (SceneType) -> Void {
    public static func invokeSceneDelegate(_ method: SceneDelegateMethod, scene: SceneType, payload: Payload) {
        method(scene)
    }
}

@available(iOS 13.0, tvOS 13.0, *)
@available(watchOS, unavailable)
extension UIScene.ConnectionOptions {
    public subscript<Definition: UISceneConnectionOptionDefinition, Payload>(
        _ definition: Definition.Type
    ) -> Payload? where Definition.Payload == Payload {
        // Perry's scene launcher supplies no typed connection payloads.
        nil
    }
}
