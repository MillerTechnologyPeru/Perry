extern int puts(const char *);
@interface NSNotificationCenter
+ (id)defaultCenter;
@end
extern int checkMessages(id, id, id);
int main(void) {
    int status = checkMessages([NSNotificationCenter defaultCenter], @"First", @"Second");
    if (!status) puts("PASS typed subjects, wildcard delivery and removal");
    return status;
}
