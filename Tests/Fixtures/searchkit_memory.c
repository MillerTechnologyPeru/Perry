// Intel macOS. PyObjC discovers SearchKit types by creating empty objects.
#include <CoreServices/CoreServices.h>

extern void _LSCopyAllApplicationURLs(CFArrayRef *urls);

static Boolean exclude(SKIndexRef index, SKDocumentRef document, void *context) {
    if (SKIndexGetDocumentCount(index) == 1 && document) ++*(int *)context;
    return 0;
}

int main(void) {
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    SKIndexRef index = SKIndexCreateWithMutableData(data, NULL, kSKIndexInverted, NULL);
    if (!index || CFGetTypeID(index) != SKIndexGetTypeID()) return 1;
    CFRelease(data);
    SKIndexDocumentIteratorRef iter = SKIndexDocumentIteratorCreate(index, NULL);
    if (!iter || CFGetTypeID(iter) != SKIndexDocumentIteratorGetTypeID() ||
        SKIndexDocumentIteratorCopyNext(iter)) return 2;
    CFRelease(iter);

    const void *values[] = {index};
    CFArrayRef indexes = CFArrayCreate(NULL, values, 1, &kCFTypeArrayCallBacks);
    SKSearchGroupRef group = SKSearchGroupCreate(indexes);
    CFRelease(indexes);
    if (!group || CFGetTypeID(group) != SKSearchGroupGetTypeID()) return 3;
    SKSearchResultsRef results = SKSearchResultsCreateWithQuery(group, CFSTR(".*"), kSKSearchRanked, 1, NULL, NULL);
    if (!results || CFGetTypeID(results) != SKSearchResultsGetTypeID() || SKSearchResultsGetCount(results)) return 4;
    CFRelease(results);

    SKDocumentRef doc = SKDocumentCreate(CFSTR("test"), NULL, CFSTR("Ring"));
    if (!doc || CFGetTypeID(doc) != SKDocumentGetTypeID()) return 5;
    if (!SKIndexAddDocumentWithText(index, doc, CFSTR("Glyph outline"), 0)) return 6;
    if (SKIndexAddDocumentWithText(index, doc, CFSTR("Duplicate"), 0)) return 7;
    if (SKIndexGetDocumentCount(index) != 1) return 8;
    iter = SKIndexDocumentIteratorCreate(index, NULL);
    SKDocumentRef copy = SKIndexDocumentIteratorCopyNext(iter);
    if (copy != doc || SKIndexDocumentIteratorCopyNext(iter)) return 9;
    CFRelease(copy);
    CFRelease(iter);

    SKSearchRef search = SKSearchCreate(index, CFSTR("glyph"), 0);
    if (!search || CFGetTypeID(search) != SKSearchGetTypeID()) return 10;
    SKDocumentID ids[2];
    CFIndex count = 0;
    if (SKSearchFindMatches(search, 2, ids, NULL, 1, &count) || count != 1 || ids[0] != 1) return 11;
    if (SKSearchFindMatches(search, 2, ids, NULL, 1, &count) || count) return 12;
    CFRelease(search);
    if (!SKIndexAddDocumentWithText(index, doc, CFSTR("Ring contour"), 1)) return 13;
    CFRelease(doc);
    CFRelease(index);
    results = SKSearchResultsCreateWithQuery(group, CFSTR("contour"), kSKSearchRanked, 1, NULL, NULL);
    if (SKSearchResultsGetCount(results) != 1) return 14;
    CFRelease(results);
    int calls = 0;
    results = SKSearchResultsCreateWithQuery(group, CFSTR("ring"), kSKSearchRanked, 1, &calls, exclude);
    if (!results || calls != 1 || SKSearchResultsGetCount(results)) return 17;
    CFRelease(results);
    results = SKSearchResultsCreateWithQuery(group, CFSTR("glyph"), kSKSearchRanked, 1, NULL, NULL);
    if (!results || SKSearchResultsGetCount(results)) return 18;
    CFRelease(results);
    CFRelease(group);

    SKSummaryRef summary = SKSummaryCreateWithString(CFSTR("Ring\nOutline"));
    if (!summary || CFGetTypeID(summary) != SKSummaryGetTypeID() || SKSummaryGetParagraphCount(summary) != 2) return 15;
    CFRelease(summary);

    CFArrayRef urls = NULL;
    _LSCopyAllApplicationURLs(&urls);
    if (!urls || CFArrayGetCount(urls) != 0) return 16;
    CFRelease(urls);
    return 0;
}
