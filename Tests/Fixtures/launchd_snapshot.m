// A login-item check reads the active launchd jobs without changing them.
@interface NSObject
- (void)release;
- (unsigned long)count;
- (id)objectAtIndex:(unsigned long)index;
- (id)objectForKey:(id)key;
- (int)intValue;
- (signed char)isEqual:(id)object;
@end
@interface NSArray : NSObject
+ (id)arrayWithObjects:(const id *)objects count:(unsigned long)count;
@end
@interface NSDictionary : NSObject
+ (id)dictionaryWithObjects:(const id *)values forKeys:(const id *)keys count:(unsigned long)count;
@end
extern id kSMDomainUserLaunchd, kSMDomainSystemLaunchd;
extern id SMCopyAllJobDictionaries(id);
extern unsigned char SMJobSubmit(id, id, void *, id *);
extern unsigned char SMJobRemove(id, id, void *, unsigned char, id *);

int main(void) {
    @autoreleasepool {
        id label = @"org.example.snapshot";
        id job = @{@"Label":label, @"ProgramArguments":@[@"/bin/sleep", @"5"]};
        if (!SMJobSubmit(kSMDomainUserLaunchd, job, 0, 0)) return 1;
        id user = SMCopyAllJobDictionaries(kSMDomainUserLaunchd);
        id system = SMCopyAllJobDictionaries(kSMDomainSystemLaunchd);
        if (!SMJobRemove(kSMDomainUserLaunchd, label, 0, 1, 0)) return 2;
        id after = SMCopyAllJobDictionaries(kSMDomainUserLaunchd);
        if (!user || !system || !after) return 3;
        if ([user count] != 1 || [system count] || [after count]) return 4;
        id entry = [user objectAtIndex:0];
        if (![[entry objectForKey:@"Label"] isEqual:label] || [[entry objectForKey:@"PID"] intValue] <= 0) return 5;
        [user release];
        [system release];
        [after release];
    }
    return 0;
}
