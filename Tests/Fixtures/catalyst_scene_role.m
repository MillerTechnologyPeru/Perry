// Craft compares the connecting session's role with the original external display role.
#import <UIKit/UIKit.h>

int main(void) {
    NSString *external = UIWindowSceneSessionRoleExternalDisplay;
    if (![external isEqualToString:@"UIWindowSceneSessionRoleExternalDisplay"]) return 1;
    if ([external isEqualToString:UIWindowSceneSessionRoleApplication]) return 2;
    if ([external isEqualToString:UIWindowSceneSessionRoleExternalDisplayNonInteractive]) return 3;
    UISceneConfiguration *config = [UISceneConfiguration configurationWithName:@"Screen"
                                                                   sessionRole:external];
    if (![[config role] isEqualToString:external]) return 4;
    if (![[config name] isEqualToString:@"Screen"]) return 5;
    return 0;
}
