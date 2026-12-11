// TextEdit: text in a rectangle of a port, broken into lines at the
// rectangle's width, with a selection or an insertion point, typed into,
// clicked in and scrolled. An edit record is the Mac's TERec behind a real
// handle, its text in another, since programs read both; what a styled
// record adds (its runs of font, face, size and color, and each line's
// height) is kept beside it. Text is drawn with QuickDraw in the record's
// port, in the Mac's own characters.

#include "PerryCarbon.h"

#include <stdlib.h>
#include <string.h>

#pragma pack(push, 2)
typedef struct {
    Rect destRect, viewRect, selRect;
    int16_t lineHeight, fontAscent;
    Point selPoint;
    int16_t selStart, selEnd, active;
    void *wordBreak, *clickLoop;
    long clickTime;
    int16_t clickLoc;
    long caretTime;
    int16_t caretState, just, teLength;
    Handle hText;
    long hDispatchRec;
    int16_t clikStuff, crOnly, txFont;
    uint8_t txFace, filler;
    int16_t txMode, txSize;
    CGrafPtr inPort;
    void *highHook, *caretHook;
    int16_t nLines;
    int16_t lineStarts[1];
} TERec;

typedef struct {
    int16_t tsFont;
    uint8_t tsFace, filler;
    int16_t tsSize;
    RGBColor tsColor;
} TextStyle;

typedef struct {
    int32_t scrpStartChar;
    int16_t scrpHeight, scrpAscent, scrpFont;
    uint8_t scrpFace, filler;
    int16_t scrpSize;
    RGBColor scrpColor;
} ScrpSTElement;
#pragma pack(pop)

typedef TERec **TEHandle;

typedef struct {
    int32_t start;
    TextStyle style;
} te_run;

typedef struct te_state {
    TEHandle handle;
    bool styled, autoView, hasNull;
    uint16_t features;
    te_run *runs;
    int runCount;
    int16_t *heights, *ascents;   // a styled record's lines
    TextStyle nullStyle;          // what is typed next, set with nothing selected
    void *hooks[16];
    Handle styleHandle;
    struct te_state *next;
} te_state;

enum { doFont = 1, doFace = 2, doSize = 4, doColor = 8, doAll = 15, addSize = 16, doToggle = 32 };

static te_state *states;

void carbon_TextFont(int16_t font) CARBON_SYMBOL(TextFont);
void carbon_TextFace(int16_t face) CARBON_SYMBOL(TextFace);
void carbon_TextSize(int16_t size) CARBON_SYMBOL(TextSize);
int16_t carbon_GetPortTextFont(CGrafPtr port) CARBON_SYMBOL(GetPortTextFont);
int16_t carbon_GetPortTextFace(CGrafPtr port) CARBON_SYMBOL(GetPortTextFace);
int16_t carbon_GetPortTextSize(CGrafPtr port) CARBON_SYMBOL(GetPortTextSize);
int16_t carbon_GetPortTextMode(CGrafPtr port) CARBON_SYMBOL(GetPortTextMode);
void carbon_MoveTo(int16_t h, int16_t v) CARBON_SYMBOL(MoveTo);
void carbon_DrawText(const void *text, int16_t first, int16_t count) CARBON_SYMBOL(DrawText);
int16_t carbon_TextWidth(const void *text, int16_t first, int16_t count) CARBON_SYMBOL(TextWidth);
void carbon_GetFontInfo(FontInfo *info) CARBON_SYMBOL(GetFontInfo);
void carbon_EraseRect(const Rect *rect) CARBON_SYMBOL(EraseRect);
void carbon_InvertRect(const Rect *rect) CARBON_SYMBOL(InvertRect);
void carbon_ClipRect(const Rect *rect) CARBON_SYMBOL(ClipRect);
void carbon_GetClip(RgnHandle region) CARBON_SYMBOL(GetClip);
void carbon_SetClip(RgnHandle region) CARBON_SYMBOL(SetClip);
void carbon_RGBForeColor(const RGBColor *color) CARBON_SYMBOL(RGBForeColor);
void carbon_GetForeColor(RGBColor *color) CARBON_SYMBOL(GetForeColor);
void carbon_UnionRgn(RgnHandle a, RgnHandle b, RgnHandle out) CARBON_SYMBOL(UnionRgn);
uint32_t carbon_TickCount(void) CARBON_SYMBOL(TickCount);
uint32_t carbon_GetDblTime(void) CARBON_SYMBOL(GetDblTime);
uint32_t carbon_GetCaretTime(void) CARBON_SYMBOL(GetCaretTime);

static Handle handle_new(long size) {
    Handle (*make)(long) = (Handle (*)(long))carbon_function(CORESERVICES, "_NewHandleClear");
    return make ? make(size) : NULL;
}

static bool handle_resize(Handle handle, long size) {
    void (*resize)(Handle, long) = (void (*)(Handle, long))carbon_function(CORESERVICES, "_SetHandleSize");
    long (*measure)(Handle) = (long (*)(Handle))carbon_function(CORESERVICES, "_GetHandleSize");
    if (!handle || !resize) return false;
    resize(handle, size);
    return !measure || measure(handle) == size;
}

static long handle_size(Handle handle) {
    long (*measure)(Handle) = (long (*)(Handle))carbon_function(CORESERVICES, "_GetHandleSize");
    return handle && measure ? measure(handle) : 0;
}

static void handle_dispose(Handle handle) {
    void (*dispose)(Handle) = (void (*)(Handle))carbon_function(CORESERVICES, "_DisposeHandle");
    if (handle && dispose) dispose(handle);
}

static te_state *state_for(TEHandle handle) {
    for (te_state *each = states; each; each = each->next)
        if (each->handle == handle) return each;
    return NULL;
}

#define TE(handle) (*(handle))
#define TEXT(handle) ((const uint8_t *)*TE(handle)->hText)

// MARK: - The port

typedef struct {
    CGrafPtr port;
    int16_t font, face, size;
    RGBColor color;
} saved_port;

static saved_port enter(TEHandle handle) {
    saved_port saved = {carbon_current_port(), 0, 0, 0, {0, 0, 0}};
    if (TE(handle)->inPort) carbon_SetPort(TE(handle)->inPort);
    CGrafPtr port = carbon_current_port();
    saved.font = carbon_GetPortTextFont(port);
    saved.face = carbon_GetPortTextFace(port);
    saved.size = carbon_GetPortTextSize(port);
    carbon_GetForeColor(&saved.color);
    return saved;
}

static void leave(saved_port saved) {
    carbon_TextFont(saved.font);
    carbon_TextFace(saved.face);
    carbon_TextSize(saved.size);
    carbon_RGBForeColor(&saved.color);
    carbon_SetPort(saved.port);
}

static void use_style(const TextStyle *style, bool color) {
    carbon_TextFont(style->tsFont);
    carbon_TextFace(style->tsFace);
    carbon_TextSize(style->tsSize);
    if (color) carbon_RGBForeColor(&style->tsColor);
}

// MARK: - Styles' runs

/// The record's one style, for a record that isn't styled.
static TextStyle plain_style(TEHandle handle) {
    return (TextStyle){TE(handle)->txFont, TE(handle)->txFace, 0, TE(handle)->txSize, {0, 0, 0}};
}

static int run_at(te_state *state, long offset) {
    int found = 0;
    for (int index = 1; index < state->runCount; index++)
        if (state->runs[index].start <= offset) found = index;
    return found;
}

static TextStyle style_at(TEHandle handle, te_state *state, long offset) {
    if (!state->styled || !state->runCount) return plain_style(handle);
    return state->runs[run_at(state, offset)].style;
}

static bool same_style(const TextStyle *a, const TextStyle *b) {
    return a->tsFont == b->tsFont && a->tsFace == b->tsFace && a->tsSize == b->tsSize && a->tsColor.red == b->tsColor.red &&
           a->tsColor.green == b->tsColor.green && a->tsColor.blue == b->tsColor.blue;
}

/// Makes a run begin at an offset, so the text from there can be restyled.
static int split_run(te_state *state, long offset) {
    int at = run_at(state, offset);
    if (state->runs[at].start == offset) return at;
    te_run *grown = realloc(state->runs, (size_t)(state->runCount + 1) * sizeof *grown);
    if (!grown) return at;
    state->runs = grown;
    memmove(&grown[at + 2], &grown[at + 1], (size_t)(state->runCount - at - 1) * sizeof *grown);
    grown[at + 1] = grown[at];
    grown[at + 1].start = (int32_t)offset;
    state->runCount++;
    return at + 1;
}

/// Runs that begin where the one before does, or past the text, go; runs
/// alike beside each other become one.
static void tidy_runs(te_state *state, long length) {
    int kept = 0;
    for (int index = 0; index < state->runCount; index++) {
        te_run run = state->runs[index];
        if (index > 0 && run.start >= length) continue;
        if (kept > 0 && state->runs[kept - 1].start == run.start) { state->runs[kept - 1] = run; continue; }
        if (kept > 0 && same_style(&state->runs[kept - 1].style, &run.style)) continue;
        state->runs[kept++] = run;
    }
    if (kept > 0) state->runs[0].start = 0;
    state->runCount = kept;
}

static void runs_inserted(te_state *state, long at, long count) {
    for (int index = 1; index < state->runCount; index++)
        if (state->runs[index].start >= at && at > 0) state->runs[index].start += (int32_t)count;
        else if (state->runs[index].start > at) state->runs[index].start += (int32_t)count;
}

static void runs_deleted(te_state *state, long from, long to, long length) {
    for (int index = 1; index < state->runCount; index++) {
        if (state->runs[index].start > to) state->runs[index].start -= (int32_t)(to - from);
        else if (state->runs[index].start > from) state->runs[index].start = (int32_t)from;
    }
    tidy_runs(state, length);
}

/// Gives the text from one offset to another a style, as the mode says:
/// which of its font, face, size and color.
static void apply_style(TEHandle handle, te_state *state, long from, long to, int16_t mode, const TextStyle *style) {
    if (!state->styled || from >= to) return;
    int first = split_run(state, from);
    if (to < TE(handle)->teLength) split_run(state, to);
    first = run_at(state, from);
    // doToggle takes a face off if all of the text already has it.
    bool toggleOff = false;
    if ((mode & doToggle) && (mode & doFace)) {
        toggleOff = true;
        for (int index = first; index < state->runCount && state->runs[index].start < to; index++)
            if ((state->runs[index].style.tsFace & style->tsFace) != style->tsFace) toggleOff = false;
    }
    for (int index = first; index < state->runCount && state->runs[index].start < to; index++) {
        TextStyle *has = &state->runs[index].style;
        if (mode & doFont) has->tsFont = style->tsFont;
        if (mode & doFace) {
            if (toggleOff) has->tsFace = (uint8_t)(has->tsFace & ~style->tsFace);
            else if (mode & doToggle) has->tsFace |= style->tsFace;
            else has->tsFace = style->tsFace;
        }
        if (mode & addSize) {
            int size = has->tsSize + style->tsSize;
            has->tsSize = (int16_t)(size < 1 ? 1 : size > 255 ? 255 : size);
        } else if (mode & doSize) has->tsSize = style->tsSize;
        if (mode & doColor) has->tsColor = style->tsColor;
    }
    tidy_runs(state, TE(handle)->teLength);
}

// MARK: - Lines

/// The width of text from one offset to another, each run in its font.
/// The port is the record's, and its font is left as the last run's.
static long measure(TEHandle handle, te_state *state, long from, long to) {
    if (to <= from) return 0;
    if (!state->styled || !state->runCount) {
        TextStyle style = plain_style(handle);
        use_style(&style, false);
        return carbon_TextWidth(TEXT(handle), (int16_t)from, (int16_t)(to - from));
    }
    long width = 0;
    for (int index = run_at(state, from); index < state->runCount && state->runs[index].start < to; index++) {
        long start = state->runs[index].start > from ? state->runs[index].start : from;
        long end = index + 1 < state->runCount && state->runs[index + 1].start < to ? state->runs[index + 1].start : to;
        use_style(&state->runs[index].style, false);
        width += carbon_TextWidth(TEXT(handle), (int16_t)start, (int16_t)(end - start));
    }
    return width;
}

static void line_metrics(TEHandle handle, te_state *state, long from, long to, int16_t *height, int16_t *ascent) {
    int16_t high = 0, rise = 0;
    int index = state->styled && state->runCount ? run_at(state, from) : 0;
    do {
        TextStyle style = state->styled && state->runCount ? state->runs[index].style : plain_style(handle);
        use_style(&style, false);
        FontInfo info = {9, 2, 0, 1};
        carbon_GetFontInfo(&info);
        if (info.ascent + info.descent + info.leading > high) high = (int16_t)(info.ascent + info.descent + info.leading);
        if (info.ascent > rise) rise = info.ascent;
        index++;
    } while (state->styled && index < state->runCount && state->runs[index].start < to);
    *height = high > 0 ? high : 12;
    *ascent = rise > 0 ? rise : 9;
}

/// Breaks the text into lines: at each return, and where a word would go
/// past the destination's right edge, unless lines end only at returns.
static void recalc(TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return;
    saved_port saved = enter(handle);
    long length = TE(handle)->teLength, width = TE(handle)->destRect.right - TE(handle)->destRect.left;
    bool wrap = TE(handle)->crOnly >= 0;
    int16_t *starts = malloc((size_t)(length + 2) * sizeof *starts);
    if (!starts) { leave(saved); return; }
    int lines = 0;
    long position = 0;
    const uint8_t *text = TEXT(handle);
    while (position < length) {
        starts[lines++] = (int16_t)position;
        long at = position, used = 0, lastBreak = -1;
        while (at < length) {
            uint8_t character = text[at];
            if (character == 13) { at++; break; }
            long wide = measure(handle, state, at, at + 1);
            if (wrap && used + wide > width && at > position) {
                if (character == ' ') {
                    // Spaces at a line's end hang past it.
                    while (at < length && text[at] == ' ') at++;
                    if (at < length && text[at] == 13) at++;
                } else if (lastBreak > position) at = lastBreak;
                break;
            }
            used += wide;
            if (character == ' ') lastBreak = at + 1;
            at++;
        }
        position = at;
    }
    starts[lines] = (int16_t)length;
    if (handle_resize((Handle)handle, (long)sizeof(TERec) + (long)lines * 2)) {
        TE(handle)->nLines = (int16_t)lines;
        memcpy(TE(handle)->lineStarts, starts, (size_t)(lines + 1) * sizeof *starts);
    }
    if (state->styled) {
        free(state->heights);
        free(state->ascents);
        state->heights = malloc((size_t)(lines + 1) * sizeof(int16_t));
        state->ascents = malloc((size_t)(lines + 1) * sizeof(int16_t));
        // One past the last, for the insertion point after a final return.
        for (int line = 0; line <= lines && state->heights && state->ascents; line++)
            line_metrics(handle, state, line < lines ? starts[line] : length, line < lines ? starts[line + 1] : length,
                         &state->heights[line], &state->ascents[line]);
    }
    free(starts);
    leave(saved);
}

static int16_t line_height(TEHandle handle, te_state *state, int line) {
    if (state->styled && state->heights && line <= TE(handle)->nLines) return state->heights[line];
    return TE(handle)->lineHeight > 0 ? TE(handle)->lineHeight : 12;
}

static int16_t line_ascent(TEHandle handle, te_state *state, int line) {
    if (state->styled && state->ascents && line <= TE(handle)->nLines) return state->ascents[line];
    return TE(handle)->fontAscent > 0 ? TE(handle)->fontAscent : 9;
}

static long line_top(TEHandle handle, te_state *state, int line) {
    long top = TE(handle)->destRect.top;
    if (!state->styled) return top + (long)line * line_height(handle, state, 0);
    for (int index = 0; index < line; index++) top += line_height(handle, state, index);
    return top;
}

/// The line an offset is on: the one after the last, for the insertion
/// point after a final return or in no text.
static int line_of(TEHandle handle, long offset) {
    int lines = TE(handle)->nLines;
    long length = TE(handle)->teLength;
    if (lines == 0) return 0;
    if (offset >= length) return length > 0 && TEXT(handle)[length - 1] == 13 ? lines : lines - 1;
    int line = 0;
    while (line + 1 < lines && TE(handle)->lineStarts[line + 1] <= offset) line++;
    return line;
}

static long line_start(TEHandle handle, int line) {
    return line < TE(handle)->nLines ? TE(handle)->lineStarts[line] : TE(handle)->teLength;
}

/// A line's end, less the return or the hanging spaces that end it.
static long line_end(TEHandle handle, int line, bool trim) {
    if (line >= TE(handle)->nLines) return TE(handle)->teLength;
    long end = TE(handle)->lineStarts[line + 1], start = TE(handle)->lineStarts[line];
    if (end > start && TEXT(handle)[end - 1] == 13) end--;
    else if (trim) while (end > start && TEXT(handle)[end - 1] == ' ') end--;
    return end;
}

static long line_left(TEHandle handle, te_state *state, int line) {
    long left = TE(handle)->destRect.left;
    int16_t just = TE(handle)->just;
    if (just != 1 && just != -1) return left;
    long room = TE(handle)->destRect.right - left - measure(handle, state, line_start(handle, line), line_end(handle, line, true));
    return left + (just == 1 ? room / 2 : room);
}

/// Where an offset is: the left of its character, the top of its line.
static Point place_of(TEHandle handle, te_state *state, long offset, int *lineOut) {
    int line = line_of(handle, offset);
    long start = line_start(handle, line);
    long h = line_left(handle, state, line) + measure(handle, state, start, offset);
    if (lineOut) *lineOut = line;
    return (Point){(int16_t)line_top(handle, state, line), (int16_t)h};
}

static long offset_at(TEHandle handle, te_state *state, Point point) {
    int lines = TE(handle)->nLines, line = 0;
    long top = TE(handle)->destRect.top;
    if (point.v < top) return 0;
    for (; line < lines; line++) {
        long bottom = top + line_height(handle, state, line);
        if (point.v < bottom) break;
        top = bottom;
    }
    if (line >= lines) {
        // Below the text: its end, which is a line of its own after a return.
        return TE(handle)->teLength;
    }
    long start = line_start(handle, line), end = line_end(handle, line, false);
    long h = line_left(handle, state, line);
    for (long at = start; at < end; at++) {
        long wide = measure(handle, state, at, at + 1);
        if (point.h < h + wide / 2 + (wide & 1)) return at;
        h += wide;
    }
    return end;
}

// MARK: - Drawing

static Rect sect(Rect a, Rect b) {
    Rect out = {a.top > b.top ? a.top : b.top, a.left > b.left ? a.left : b.left, a.bottom < b.bottom ? a.bottom : b.bottom,
                a.right < b.right ? a.right : b.right};
    if (out.bottom < out.top) out.bottom = out.top;
    if (out.right < out.left) out.right = out.left;
    return out;
}

/// Draws the text in the view, or the part of it in a rectangle, and the
/// selection or the insertion point over it if the record is active.
static void redraw(TEHandle handle, const Rect *update) {
    te_state *state = state_for(handle);
    if (!state || !TE(handle)->inPort) return;
    saved_port saved = enter(handle);
    Rect clip = update ? sect(TE(handle)->viewRect, *update) : TE(handle)->viewRect;
    RgnHandle old = carbon_region_new(&(Rect){0, 0, 0, 0});
    carbon_GetClip(old);
    carbon_ClipRect(&clip);
    carbon_EraseRect(&clip);
    int lines = TE(handle)->nLines;
    long top = TE(handle)->destRect.top;
    long selStart = TE(handle)->selStart, selEnd = TE(handle)->selEnd;
    bool active = TE(handle)->active != 0;
    for (int line = 0; line <= lines; line++) {
        long height = line_height(handle, state, line), bottom = top + height;
        if (bottom > clip.top && top < clip.bottom) {
            long start = line_start(handle, line), end = line_end(handle, line, false), whole = line < lines ? TE(handle)->lineStarts[line + 1] : end;
            long h = line_left(handle, state, line);
            // The text, each run in its own style.
            for (long at = start; at < end;) {
                TextStyle style = style_at(handle, state, at);
                long stop = end;
                if (state->styled && state->runCount) {
                    int run = run_at(state, at);
                    if (run + 1 < state->runCount && state->runs[run + 1].start < end) stop = state->runs[run + 1].start;
                }
                use_style(&style, state->styled);
                carbon_MoveTo((int16_t)h, (int16_t)(top + line_ascent(handle, state, line)));
                carbon_DrawText(TEXT(handle), (int16_t)at, (int16_t)(stop - at));
                h += carbon_TextWidth(TEXT(handle), (int16_t)at, (int16_t)(stop - at));
                at = stop;
            }
            if (active && selStart == selEnd) {
                if (TE(handle)->caretState && line_of(handle, selStart) == line) {
                    Point at = place_of(handle, state, selStart, NULL);
                    Rect caret = {(int16_t)top, (int16_t)(at.h - 1), (int16_t)bottom, at.h};
                    carbon_InvertRect(&caret);
                }
            } else if (active && selStart < whole && selEnd > start && line < lines) {
                // From the selection's start, or the line's, to its end, or
                // the view's edge if it goes on past the line's.
                long from = selStart > start ? selStart : start;
                Rect hilite = {(int16_t)top, 0, (int16_t)bottom, 0};
                hilite.left = selStart > start ? (int16_t)(line_left(handle, state, line) + measure(handle, state, start, from)) : TE(handle)->viewRect.left;
                hilite.right = selEnd < whole ? (int16_t)(line_left(handle, state, line) + measure(handle, state, start, selEnd)) : TE(handle)->viewRect.right;
                if (hilite.right > hilite.left) carbon_InvertRect(&hilite);
            }
        }
        top = bottom;
        if (top >= clip.bottom) break;
    }
    carbon_SetClip(old);
    carbon_region_dispose(old);
    CGrafPtr port = carbon_current_port();
    leave(saved);
    if (port && port->window) carbon_port_flush(port);
}

/// The selection's rectangle: the insertion point's, or the first line's part.
static void set_selection_rect(TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return;
    saved_port saved = enter(handle);
    int line = 0;
    Point at = place_of(handle, state, TE(handle)->selStart, &line);
    TE(handle)->selPoint = at;
    TE(handle)->selRect = (Rect){at.v, at.h, (int16_t)(at.v + line_height(handle, state, line)), at.h};
    if (TE(handle)->selEnd > TE(handle)->selStart) {
        int last = 0;
        Point end = place_of(handle, state, TE(handle)->selEnd, &last);
        TE(handle)->selRect.right = last == line ? end.h : TE(handle)->viewRect.right;
        TE(handle)->selRect.bottom = (int16_t)(end.v + line_height(handle, state, last));
    }
    leave(saved);
}

static void changed(TEHandle handle) {
    recalc(handle);
    set_selection_rect(handle);
}

// MARK: - Making records

static TEHandle te_new(const Rect *dest, const Rect *view, bool styled) {
    if (!dest || !view) return NULL;
    TEHandle handle = (TEHandle)handle_new(sizeof(TERec));
    te_state *state = calloc(1, sizeof *state);
    Handle text = handle_new(0);
    if (!handle || !state || !text) {
        handle_dispose((Handle)handle);
        handle_dispose(text);
        free(state);
        return NULL;
    }
    CGrafPtr port = carbon_current_port();
    FontInfo info = {9, 2, 0, 1};
    carbon_GetFontInfo(&info);
    TERec *record = TE(handle);
    record->destRect = *dest;
    record->viewRect = *view;
    record->hText = text;
    record->inPort = port;
    record->txFont = port ? carbon_GetPortTextFont(port) : 0;
    record->txFace = port ? (uint8_t)carbon_GetPortTextFace(port) : 0;
    record->txSize = port ? carbon_GetPortTextSize(port) : 12;
    record->txMode = port ? carbon_GetPortTextMode(port) : 1;
    record->lineHeight = (int16_t)(info.ascent + info.descent + info.leading);
    record->fontAscent = info.ascent;
    record->caretState = 0;
    state->handle = handle;
    state->styled = styled;
    state->autoView = false;
    if (styled) {
        state->runs = calloc(1, sizeof *state->runs);
        state->runCount = state->runs ? 1 : 0;
        if (state->runs) state->runs[0].style = plain_style(handle);
        // A styled record's size is -1, and its lines' heights are its styles'.
        record->txSize = -1;
        record->lineHeight = -1;
        record->fontAscent = -1;
        if (state->runs) state->runs[0].style.tsSize = port ? carbon_GetPortTextSize(port) : 12;
    }
    state->next = states;
    states = state;
    changed(handle);
    return handle;
}

TEHandle carbon_TENew(const Rect *dest, const Rect *view) CARBON_SYMBOL(TENew);
TEHandle carbon_TENew(const Rect *dest, const Rect *view) { return te_new(dest, view, false); }

TEHandle carbon_TEStyleNew(const Rect *dest, const Rect *view) CARBON_SYMBOL(TEStyleNew);
TEHandle carbon_TEStyleNew(const Rect *dest, const Rect *view) { return te_new(dest, view, true); }

void carbon_TEDispose(TEHandle handle) CARBON_SYMBOL(TEDispose);
void carbon_TEDispose(TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return;
    for (te_state **link = &states; *link; link = &(*link)->next)
        if (*link == state) { *link = state->next; break; }
    handle_dispose(TE(handle)->hText);
    handle_dispose(state->styleHandle);
    handle_dispose((Handle)handle);
    free(state->runs);
    free(state->heights);
    free(state->ascents);
    free(state);
}

// MARK: - Text

/// Replaces the text from one offset to another with other text.
static bool replace(TEHandle handle, long from, long to, const void *bytes, long count) {
    te_state *state = state_for(handle);
    long length = TE(handle)->teLength;
    if (!state || from < 0 || to < from || to > length || count < 0 || length - (to - from) + count > 32767) return false;
    long after = length - (to - from) + count;
    Handle text = TE(handle)->hText;
    if (after > length && !handle_resize(text, after)) return false;
    uint8_t *data = (uint8_t *)*text;
    memmove(data + from + count, data + to, (size_t)(length - to));
    if (count) memcpy(data + from, bytes, (size_t)count);
    if (after < length) handle_resize(text, after);
    TE(handle)->teLength = (int16_t)after;
    if (state->styled && state->runCount) {
        if (to > from) runs_deleted(state, from, to, after - count);
        if (count) runs_inserted(state, from, count);
        tidy_runs(state, after ? after : 1);
    }
    return true;
}

void carbon_TESetText(const void *text, long length, TEHandle handle) CARBON_SYMBOL(TESetText);
void carbon_TESetText(const void *text, long length, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || length < 0) return;
    if (length > 32767) length = 32767;
    if (!replace(handle, 0, TE(handle)->teLength, text, length)) return;
    if (state->styled && state->runCount) state->runCount = 1;
    // The insertion point is after the text, which isn't drawn until asked.
    TE(handle)->selStart = TE(handle)->selEnd = (int16_t)length;
    changed(handle);
}

Handle carbon_TEGetText(TEHandle handle) CARBON_SYMBOL(TEGetText);
Handle carbon_TEGetText(TEHandle handle) { return state_for(handle) ? TE(handle)->hText : NULL; }

void carbon_TECalText(TEHandle handle) CARBON_SYMBOL(TECalText);
void carbon_TECalText(TEHandle handle) {
    if (!state_for(handle)) return;
    // The program may have put text in the handle itself.
    long size = handle_size(TE(handle)->hText);
    if (TE(handle)->teLength > size) TE(handle)->teLength = (int16_t)size;
    changed(handle);
}

void carbon_TESelView(TEHandle handle) CARBON_SYMBOL(TESelView);

static void after_edit(TEHandle handle) {
    changed(handle);
    TE(handle)->caretState = 0xFF;
    TE(handle)->caretTime = (long)carbon_TickCount();
    te_state *state = state_for(handle);
    if (state && state->autoView) carbon_TESelView(handle);
    redraw(handle, NULL);
}

/// Puts text in just before the selection, which stays as it was.
void carbon_TEInsert(const void *text, long length, TEHandle handle) CARBON_SYMBOL(TEInsert);
void carbon_TEInsert(const void *text, long length, TEHandle handle) {
    if (!state_for(handle) || length <= 0 || !text) return;
    long at = TE(handle)->selStart;
    if (!replace(handle, at, at, text, length)) return;
    TE(handle)->selStart = (int16_t)(TE(handle)->selStart + length);
    TE(handle)->selEnd = (int16_t)(TE(handle)->selEnd + length);
    after_edit(handle);
}

void carbon_TEDelete(TEHandle handle) CARBON_SYMBOL(TEDelete);
void carbon_TEDelete(TEHandle handle) {
    if (!state_for(handle)) return;
    long from = TE(handle)->selStart, to = TE(handle)->selEnd;
    if (to <= from || !replace(handle, from, to, NULL, 0)) return;
    TE(handle)->selEnd = (int16_t)from;
    after_edit(handle);
}

void carbon_TESetSelect(long start, long end, TEHandle handle) CARBON_SYMBOL(TESetSelect);
void carbon_TESetSelect(long start, long end, TEHandle handle) {
    if (!state_for(handle)) return;
    long length = TE(handle)->teLength;
    if (start < 0) start = 0;
    if (end < 0) end = 0;
    if (start > length) start = length;
    if (end > length) end = length;
    if (end < start) { long swap = start; start = end; end = swap; }
    TE(handle)->selStart = (int16_t)start;
    TE(handle)->selEnd = (int16_t)end;
    te_state *state = state_for(handle);
    state->hasNull = false;
    set_selection_rect(handle);
    TE(handle)->caretState = 0xFF;
    redraw(handle, NULL);
}

static bool word_character(uint8_t character) {
    return (character >= '0' && character <= '9') || (character >= 'A' && character <= 'Z') || (character >= 'a' && character <= 'z') ||
           character >= 0x80 || character == '_' || character == '\'';
}

/// A key typed into the record: a character replaces the selection,
/// Backspace takes it or the character before away, the arrows move the
/// insertion point.
void carbon_TEKey(int16_t key, TEHandle handle) CARBON_SYMBOL(TEKey);
void carbon_TEKey(int16_t key, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return;
    uint8_t character = (uint8_t)key;
    long start = TE(handle)->selStart, end = TE(handle)->selEnd, length = TE(handle)->teLength;
    if (character >= 0x1C && character <= 0x1F) {
        long to = start;
        if (character == 0x1C) to = end > start ? start : start > 0 ? start - 1 : 0;
        else if (character == 0x1D) to = end > start ? end : end < length ? end + 1 : length;
        else {
            saved_port saved = enter(handle);
            int line = 0;
            Point at = place_of(handle, state, character == 0x1E ? start : end, &line);
            if (character == 0x1E) to = line == 0 ? 0 : offset_at(handle, state, (Point){(int16_t)(at.v - 1), at.h});
            else to = line >= line_of(handle, length) ? length
                                                      : offset_at(handle, state, (Point){(int16_t)(at.v + line_height(handle, state, line)), at.h});
            leave(saved);
        }
        TE(handle)->selStart = TE(handle)->selEnd = (int16_t)to;
        state->hasNull = false;
        after_edit(handle);
        return;
    }
    if (character == 8) {
        if (end > start) { carbon_TEDelete(handle); return; }
        if (start == 0) return;
        if (!replace(handle, start - 1, start, NULL, 0)) return;
        TE(handle)->selStart = TE(handle)->selEnd = (int16_t)(start - 1);
        after_edit(handle);
        return;
    }
    if (!replace(handle, start, end, &character, 1)) return;
    if (state->styled && state->hasNull) {
        apply_style(handle, state, start, start + 1, doAll, &state->nullStyle);
        state->hasNull = false;
    }
    TE(handle)->selStart = TE(handle)->selEnd = (int16_t)(start + 1);
    after_edit(handle);
}

// MARK: - Clicks, activity and time

/// A click in the text, followed until the button comes up: it puts the
/// insertion point there, a drag selects, a double click selects a word
/// and drags by words, and with `extend` the selection reaches to here.
void carbon_TEClick(Point point, Boolean extend, TEHandle handle) CARBON_SYMBOL(TEClick);
void carbon_TEClick(Point point, Boolean extend, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return;
    saved_port saved = enter(handle);
    long at = offset_at(handle, state, point);
    leave(saved);
    uint32_t now = carbon_TickCount();
    bool words = !extend && at == TE(handle)->clickLoc && now - (uint32_t)TE(handle)->clickTime <= carbon_GetDblTime();
    long anchorStart = at, anchorEnd = at;
    if (extend) {
        // The end of the selection farther from the click stays.
        long start = TE(handle)->selStart, end = TE(handle)->selEnd;
        anchorStart = anchorEnd = at < (start + end) / 2 ? end : start;
    } else if (words) {
        const uint8_t *text = TEXT(handle);
        long length = TE(handle)->teLength;
        while (anchorStart > 0 && word_character(text[anchorStart - 1])) anchorStart--;
        while (anchorEnd < length && word_character(text[anchorEnd])) anchorEnd++;
    }
    state->hasNull = false;
    WindowRef window = TE(handle)->inPort ? TE(handle)->inPort->window : NULL;
    Point global, mouse = point;
    bool first = true;
    long last = -1;
    while (first || carbon_track_mouse(&global)) {
        if (!first && window) mouse = (Point){(int16_t)(global.v - window->bounds.top), (int16_t)(global.h - window->bounds.left)};
        first = false;
        if (TE(handle)->clickLoop && !((Boolean (*)(TERec *))TE(handle)->clickLoop)(TE(handle))) break;
        saved = enter(handle);
        long over = offset_at(handle, state, mouse);
        leave(saved);
        if (over == last) continue;
        last = over;
        long from = over < anchorStart ? over : anchorStart, to = over > anchorEnd ? over : anchorEnd;
        if (words) {
            const uint8_t *text = TEXT(handle);
            long length = TE(handle)->teLength;
            while (from > 0 && from < anchorStart && word_character(text[from - 1])) from--;
            while (to < length && to > anchorEnd && word_character(text[to])) to++;
        }
        TE(handle)->selStart = (int16_t)from;
        TE(handle)->selEnd = (int16_t)to;
        set_selection_rect(handle);
        TE(handle)->caretState = 0xFF;
        redraw(handle, NULL);
    }
    TE(handle)->clickTime = (long)now;
    TE(handle)->clickLoc = (int16_t)at;
    TE(handle)->caretTime = (long)carbon_TickCount();
}

void carbon_TEActivate(TEHandle handle) CARBON_SYMBOL(TEActivate);
void carbon_TEActivate(TEHandle handle) {
    if (!state_for(handle) || TE(handle)->active) return;
    TE(handle)->active = 1;
    TE(handle)->caretState = 0xFF;
    TE(handle)->caretTime = (long)carbon_TickCount();
    redraw(handle, NULL);
}

void carbon_TEDeactivate(TEHandle handle) CARBON_SYMBOL(TEDeactivate);
void carbon_TEDeactivate(TEHandle handle) {
    if (!state_for(handle) || !TE(handle)->active) return;
    TE(handle)->active = 0;
    redraw(handle, NULL);
}

/// Blinks the insertion point: called often, it turns it on or off each
/// time the caret's time has gone by.
void carbon_TEIdle(TEHandle handle) CARBON_SYMBOL(TEIdle);
void carbon_TEIdle(TEHandle handle) {
    if (!state_for(handle) || !TE(handle)->active || TE(handle)->selStart != TE(handle)->selEnd) return;
    uint32_t now = carbon_TickCount();
    if (now - (uint32_t)TE(handle)->caretTime < carbon_GetCaretTime()) return;
    TE(handle)->caretTime = (long)now;
    TE(handle)->caretState = TE(handle)->caretState ? 0 : 0xFF;
    Rect caret = {TE(handle)->selRect.top, (int16_t)(TE(handle)->selRect.left - 1), TE(handle)->selRect.bottom,
                  (int16_t)(TE(handle)->selRect.left + 1)};
    redraw(handle, &caret);
}

void carbon_TEUpdate(const Rect *update, TEHandle handle) CARBON_SYMBOL(TEUpdate);
void carbon_TEUpdate(const Rect *update, TEHandle handle) {
    if (state_for(handle)) redraw(handle, update);
}

// MARK: - Scrolling

void carbon_TEScroll(int16_t dh, int16_t dv, TEHandle handle) CARBON_SYMBOL(TEScroll);
void carbon_TEScroll(int16_t dh, int16_t dv, TEHandle handle) {
    if (!state_for(handle) || (!dh && !dv)) return;
    carbon_OffsetRect(&TE(handle)->destRect, dh, dv);
    set_selection_rect(handle);
    redraw(handle, NULL);
}

static long text_height(TEHandle handle, te_state *state) {
    int lines = TE(handle)->nLines;
    long length = TE(handle)->teLength;
    // A final return leaves a line under it for the insertion point.
    if (length > 0 && TEXT(handle)[length - 1] == 13) lines++;
    return line_top(handle, state, lines) - TE(handle)->destRect.top;
}

/// Scrolls, but not past the text's last line or before its first.
void carbon_TEPinScroll(int16_t dh, int16_t dv, TEHandle handle) CARBON_SYMBOL(TEPinScroll);
void carbon_TEPinScroll(int16_t dh, int16_t dv, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return;
    const Rect *view = &TE(handle)->viewRect, *dest = &TE(handle)->destRect;
    long top = dest->top + dv, least = view->bottom - text_height(handle, state);
    if (least > view->top) least = view->top;
    if (top < least) top = least;
    if (top > view->top) top = view->top;
    long left = dest->left + dh, width = dest->right - dest->left, leastLeft = view->right - width;
    if (leastLeft > view->left) leastLeft = view->left;
    if (left < leastLeft) left = leastLeft;
    if (left > view->left) left = view->left;
    carbon_TEScroll((int16_t)(left - dest->left), (int16_t)(top - dest->top), handle);
}

/// Scrolls the selection's start into view, if the record scrolls itself.
void carbon_TESelView(TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || !state->autoView) return;
    saved_port saved = enter(handle);
    int line = 0;
    Point at = place_of(handle, state, TE(handle)->selStart, &line);
    long bottom = at.v + line_height(handle, state, line);
    leave(saved);
    const Rect *view = &TE(handle)->viewRect;
    int16_t dv = 0, dh = 0;
    if (at.v < view->top) dv = (int16_t)(view->top - at.v);
    else if (bottom > view->bottom) dv = (int16_t)(view->bottom - bottom);
    if (at.h < view->left) dh = (int16_t)(view->left - at.h);
    else if (at.h > view->right) dh = (int16_t)(view->right - at.h);
    if (!dh && !dv) return;
    carbon_OffsetRect(&TE(handle)->destRect, dh, dv);
    set_selection_rect(handle);
}

void carbon_TEAutoView(Boolean automatic, TEHandle handle) CARBON_SYMBOL(TEAutoView);
void carbon_TEAutoView(Boolean automatic, TEHandle handle) {
    te_state *state = state_for(handle);
    if (state) state->autoView = automatic != 0;
}

/// A feature of a record turned on (1), off (0) or only asked about (-1):
/// what it was before. Feature 0 is scrolling itself.
int16_t carbon_TEFeatureFlag(int16_t feature, int16_t action, TEHandle handle) CARBON_SYMBOL(TEFeatureFlag);
int16_t carbon_TEFeatureFlag(int16_t feature, int16_t action, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || feature < 0 || feature > 15) return 0;
    bool was = feature == 0 ? state->autoView : (state->features >> feature) & 1;
    if (action == 0 || action == 1) {
        if (feature == 0) state->autoView = action == 1;
        state->features = (uint16_t)((state->features & ~(1u << feature)) | (action == 1 ? 1u << feature : 0));
    }
    return was ? 1 : 0;
}

void carbon_TESetAlignment(int16_t just, TEHandle handle) CARBON_SYMBOL(TESetAlignment);
void carbon_TESetAlignment(int16_t just, TEHandle handle) {
    if (!state_for(handle)) return;
    TE(handle)->just = just;
    set_selection_rect(handle);
}

// MARK: - Places

int16_t carbon_TEGetOffset(Point point, TEHandle handle) CARBON_SYMBOL(TEGetOffset);
int16_t carbon_TEGetOffset(Point point, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return 0;
    saved_port saved = enter(handle);
    long offset = offset_at(handle, state, point);
    leave(saved);
    return (int16_t)offset;
}

/// Where a character is: its left, and the bottom of its line.
Point carbon_TEGetPoint(int16_t offset, TEHandle handle) CARBON_SYMBOL(TEGetPoint);
Point carbon_TEGetPoint(int16_t offset, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return (Point){0, 0};
    if (offset < 0) offset = 0;
    if (offset > TE(handle)->teLength) offset = TE(handle)->teLength;
    saved_port saved = enter(handle);
    int line = 0;
    Point at = place_of(handle, state, offset, &line);
    at.v = (int16_t)(at.v + line_height(handle, state, line));
    leave(saved);
    return at;
}

/// The height of the lines from one to another, counted from 1; a line of
/// 0 is the first, as Mac OS 9.2.2 has it.
long carbon_TEGetHeight(long endLine, long startLine, TEHandle handle) CARBON_SYMBOL(TEGetHeight);
long carbon_TEGetHeight(long endLine, long startLine, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return 0;
    long lines = TE(handle)->nLines;
    if (endLine <= 0) endLine = 1;
    if (endLine > lines) endLine = lines;
    if (startLine <= 0) startLine = 1;
    if (startLine > endLine) return 0;
    long height = 0;
    for (long line = startLine; line <= endLine; line++) height += line_height(handle, state, (int)(line - 1));
    return height;
}

OSErr carbon_TEGetHiliteRgn(RgnHandle region, TEHandle handle) CARBON_SYMBOL(TEGetHiliteRgn);
OSErr carbon_TEGetHiliteRgn(RgnHandle region, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || !region) return paramErr;
    carbon_region_set(region, &(Rect){0, 0, 0, 0});
    long selStart = TE(handle)->selStart, selEnd = TE(handle)->selEnd;
    if (selEnd <= selStart) return noErr;
    saved_port saved = enter(handle);
    RgnHandle part = carbon_region_new(&(Rect){0, 0, 0, 0});
    for (int line = line_of(handle, selStart); line < TE(handle)->nLines; line++) {
        long start = line_start(handle, line), whole = TE(handle)->lineStarts[line + 1];
        if (start >= selEnd) break;
        long top = line_top(handle, state, line);
        Rect rect = {(int16_t)top, 0, (int16_t)(top + line_height(handle, state, line)), 0};
        rect.left = selStart > start ? (int16_t)(line_left(handle, state, line) + measure(handle, state, start, selStart)) : TE(handle)->viewRect.left;
        rect.right = selEnd < whole ? (int16_t)(line_left(handle, state, line) + measure(handle, state, start, selEnd)) : TE(handle)->viewRect.right;
        carbon_region_set(part, &rect);
        carbon_UnionRgn(region, part, region);
    }
    carbon_region_dispose(part);
    leave(saved);
    return noErr;
}

// MARK: - The scrap

static Handle scrap;
static long scrap_length;
static te_run *scrap_runs;
static int scrap_run_count;

Handle carbon_TEScrapHandle(void) CARBON_SYMBOL(TEScrapHandle);
Handle carbon_TEScrapHandle(void) {
    if (!scrap) scrap = handle_new(0);
    return scrap;
}

Handle carbon_TEGetScrapHandle(void) CARBON_SYMBOL(TEGetScrapHandle);
Handle carbon_TEGetScrapHandle(void) { return carbon_TEScrapHandle(); }

void carbon_TESetScrapHandle(Handle value) CARBON_SYMBOL(TESetScrapHandle);
void carbon_TESetScrapHandle(Handle value) { scrap = value; }

long carbon_TEGetScrapLength(void) CARBON_SYMBOL(TEGetScrapLength);
long carbon_TEGetScrapLength(void) { return scrap_length; }

void carbon_TESetScrapLength(long length) CARBON_SYMBOL(TESetScrapLength);
void carbon_TESetScrapLength(long length) { scrap_length = length < 0 ? 0 : length; }

void carbon_TECopy(TEHandle handle) CARBON_SYMBOL(TECopy);
void carbon_TECopy(TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return;
    long from = TE(handle)->selStart, to = TE(handle)->selEnd;
    if (!carbon_TEScrapHandle() || !handle_resize(scrap, to - from)) return;
    if (to > from) memcpy(*scrap, TEXT(handle) + from, (size_t)(to - from));
    scrap_length = to - from;
    // A styled record's styles go with its text.
    free(scrap_runs);
    scrap_runs = NULL;
    scrap_run_count = 0;
    if (state->styled && state->runCount && to > from) {
        scrap_runs = malloc((size_t)state->runCount * sizeof *scrap_runs);
        for (int index = run_at(state, from); scrap_runs && index < state->runCount && state->runs[index].start < to; index++) {
            scrap_runs[scrap_run_count] = state->runs[index];
            scrap_runs[scrap_run_count].start = state->runs[index].start > from ? (int32_t)(state->runs[index].start - from) : 0;
            scrap_run_count++;
        }
    }
}

void carbon_TECut(TEHandle handle) CARBON_SYMBOL(TECut);
void carbon_TECut(TEHandle handle) {
    carbon_TECopy(handle);
    carbon_TEDelete(handle);
}

static void paste(TEHandle handle, bool styles) {
    te_state *state = state_for(handle);
    if (!state || !scrap) return;
    long from = TE(handle)->selStart, to = TE(handle)->selEnd;
    if (!replace(handle, from, to, *scrap, scrap_length)) return;
    if (styles && state->styled)
        for (int index = 0; index < scrap_run_count; index++) {
            long start = from + scrap_runs[index].start;
            long end = index + 1 < scrap_run_count ? from + scrap_runs[index + 1].start : from + scrap_length;
            apply_style(handle, state, start, end, doAll, &scrap_runs[index].style);
        }
    TE(handle)->selStart = TE(handle)->selEnd = (int16_t)(from + scrap_length);
    after_edit(handle);
}

void carbon_TEPaste(TEHandle handle) CARBON_SYMBOL(TEPaste);
void carbon_TEPaste(TEHandle handle) { paste(handle, false); }

void carbon_TEStylePaste(TEHandle handle) CARBON_SYMBOL(TEStylePaste);
void carbon_TEStylePaste(TEHandle handle) { paste(handle, true); }

/// TextEdit's scrap from the system's: its text, in the Mac's characters
/// (those past Latin-1 as question marks), its lines ended by returns.
OSErr carbon_TEFromScrap(void) CARBON_SYMBOL(TEFromScrap);
OSErr carbon_TEFromScrap(void) {
    carbon_application();
    id board = SEND(CLASS("NSPasteboard"), "generalPasteboard");
    id string = board ? SEND1(board, "stringForType:", carbon_string("NSStringPboardType")) : NULL;
    const uint8_t *utf8 = string ? (const uint8_t *)((const char *(*)(id, SEL))objc_send)(string, SELECTOR("UTF8String")) : NULL;
    if (!utf8) return -102;   // noTypeErr
    size_t bytes = strlen((const char *)utf8);
    if (!carbon_TEScrapHandle() || !handle_resize(scrap, (long)bytes)) return memFullErr;
    uint8_t *out = (uint8_t *)*scrap;
    long length = 0;
    for (size_t index = 0; index < bytes; index++) {
        uint8_t byte = utf8[index];
        if (byte < 0x80) out[length++] = byte == '\n' ? 13 : byte;
        else if ((byte & 0xE0) == 0xC0 && index + 1 < bytes && byte <= 0xC3) out[length++] = (uint8_t)((byte & 3) << 6 | (utf8[++index] & 0x3F));
        else if ((byte & 0xC0) != 0x80) out[length++] = '?';
    }
    handle_resize(scrap, length);
    scrap_length = length;
    free(scrap_runs);
    scrap_runs = NULL;
    scrap_run_count = 0;
    return noErr;
}

OSErr carbon_TEToScrap(void) CARBON_SYMBOL(TEToScrap);
OSErr carbon_TEToScrap(void) {
    if (!scrap || !*scrap) return -100;   // noScrapErr
    char *utf8 = malloc((size_t)scrap_length * 2 + 1);
    if (!utf8) return memFullErr;
    size_t out = 0;
    for (long index = 0; index < scrap_length; index++) {
        uint8_t byte = (uint8_t)(*scrap)[index];
        if (byte < 0x80) utf8[out++] = byte == 13 ? '\n' : (char)byte;
        else {
            utf8[out++] = (char)(0xC0 | byte >> 6);
            utf8[out++] = (char)(0x80 | (byte & 0x3F));
        }
    }
    utf8[out] = 0;
    carbon_application();
    id board = SEND(CLASS("NSPasteboard"), "generalPasteboard");
    id type = carbon_string("NSStringPboardType");
    id types = SEND1(CLASS("NSArray"), "arrayWithObject:", type);
    if (board) {
        ((long (*)(id, SEL, id, id))objc_send)(board, SELECTOR("declareTypes:owner:"), types, NULL);
        ((signed char (*)(id, SEL, id, id))objc_send)(board, SELECTOR("setString:forType:"), carbon_string(utf8), type);
    }
    free(utf8);
    return board ? noErr : -100;
}

// MARK: - Styles

void carbon_TESetStyle(int16_t mode, const TextStyle *style, Boolean draw, TEHandle handle) CARBON_SYMBOL(TESetStyle);
void carbon_TESetStyle(int16_t mode, const TextStyle *style, Boolean draw, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || !style || !state->styled) return;
    long from = TE(handle)->selStart, to = TE(handle)->selEnd;
    if (from == to) {
        // Nothing selected: the style is for what is typed next.
        if (!state->hasNull) state->nullStyle = style_at(handle, state, from > 0 ? from - 1 : 0);
        if (mode & doFont) state->nullStyle.tsFont = style->tsFont;
        if (mode & doFace) state->nullStyle.tsFace = mode & doToggle ? (uint8_t)(state->nullStyle.tsFace ^ style->tsFace) : style->tsFace;
        if (mode & addSize) state->nullStyle.tsSize = (int16_t)(state->nullStyle.tsSize + style->tsSize);
        else if (mode & doSize) state->nullStyle.tsSize = style->tsSize;
        if (mode & doColor) state->nullStyle.tsColor = style->tsColor;
        state->hasNull = true;
        return;
    }
    apply_style(handle, state, from, to, mode, style);
    // Without redrawing the lines stay as they were, until TECalText.
    if (draw) {
        changed(handle);
        redraw(handle, NULL);
    }
}

void carbon_TEReplaceStyle(int16_t mode, const TextStyle *old, const TextStyle *new, Boolean draw, TEHandle handle) CARBON_SYMBOL(TEReplaceStyle);
void carbon_TEReplaceStyle(int16_t mode, const TextStyle *old, const TextStyle *new, Boolean draw, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || !old || !new || !state->styled) return;
    long from = TE(handle)->selStart, to = TE(handle)->selEnd;
    if (from >= to) return;
    split_run(state, from);
    if (to < TE(handle)->teLength) split_run(state, to);
    for (int index = run_at(state, from); index < state->runCount && state->runs[index].start < to; index++) {
        TextStyle *has = &state->runs[index].style;
        // Only the runs that have all of the old style asked about.
        bool match = (!(mode & doFont) || has->tsFont == old->tsFont) && (!(mode & doFace) || has->tsFace == old->tsFace) &&
                     (!(mode & doSize) || has->tsSize == old->tsSize) &&
                     (!(mode & doColor) || (has->tsColor.red == old->tsColor.red && has->tsColor.green == old->tsColor.green &&
                                            has->tsColor.blue == old->tsColor.blue));
        if (!match) continue;
        if (mode & doFont) has->tsFont = new->tsFont;
        if (mode & doFace) has->tsFace = new->tsFace;
        if (mode & doSize) has->tsSize = new->tsSize;
        if (mode & doColor) has->tsColor = new->tsColor;
    }
    tidy_runs(state, TE(handle)->teLength);
    // Without redrawing the lines stay as they were, until TECalText.
    if (draw) {
        changed(handle);
        redraw(handle, NULL);
    }
}

void carbon_TEGetStyle(int16_t offset, TextStyle *style, int16_t *lineHeight, int16_t *ascent, TEHandle handle) CARBON_SYMBOL(TEGetStyle);
void carbon_TEGetStyle(int16_t offset, TextStyle *style, int16_t *lineHeight, int16_t *ascent, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return;
    TextStyle found = style_at(handle, state, offset);
    if (style) *style = found;
    saved_port saved = enter(handle);
    use_style(&found, false);
    FontInfo info = {9, 2, 0, 1};
    carbon_GetFontInfo(&info);
    leave(saved);
    if (lineHeight) *lineHeight = (int16_t)(info.ascent + info.descent + info.leading);
    if (ascent) *ascent = info.ascent;
}

/// Which of the attributes asked about are the same all through the
/// selection: the mode comes back with only those, and the style with
/// their values. True if all that were asked about are.
Boolean carbon_TEContinuousStyle(int16_t *mode, TextStyle *style, TEHandle handle) CARBON_SYMBOL(TEContinuousStyle);
Boolean carbon_TEContinuousStyle(int16_t *mode, TextStyle *style, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || !mode || !style) return 0;
    long from = TE(handle)->selStart, to = TE(handle)->selEnd;
    TextStyle first = from == to && state->hasNull ? state->nullStyle : style_at(handle, state, from == to && from > 0 ? from - 1 : from);
    int16_t asked = *mode, same = (int16_t)(asked & doAll);
    uint8_t faces = first.tsFace;
    bool sameFace = true;
    if (state->styled && state->runCount && to > from)
        for (int index = run_at(state, from) + 1; index < state->runCount && state->runs[index].start < to; index++) {
            const TextStyle *other = &state->runs[index].style;
            if (other->tsFont != first.tsFont) same &= ~doFont;
            if (other->tsSize != first.tsSize) same &= ~doSize;
            if (other->tsColor.red != first.tsColor.red || other->tsColor.green != first.tsColor.green || other->tsColor.blue != first.tsColor.blue)
                same &= ~doColor;
            faces &= other->tsFace;   // the faces every run has
            if (other->tsFace != first.tsFace) sameFace = false;
        }
    // Runs of different faces with none in common have no continuous face.
    if (!sameFace && !faces) same &= ~doFace;
    *mode = same;
    if (same & doFont) style->tsFont = first.tsFont;
    if (same & doFace) style->tsFace = faces;
    if (same & doSize) style->tsSize = first.tsSize;
    if (same & doColor) style->tsColor = first.tsColor;
    return same == (asked & doAll);
}

long carbon_TENumStyles(long start, long end, TEHandle handle) CARBON_SYMBOL(TENumStyles);
long carbon_TENumStyles(long start, long end, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return 0;
    if (!state->styled || !state->runCount || end <= start) return 1;
    long count = 1;
    for (int index = run_at(state, start) + 1; index < state->runCount && state->runs[index].start < end; index++) count++;
    return count;
}

/// The selection's styles as a style scrap: how many, and for each where
/// it starts in the selection, its line's height and ascent, and the style.
Handle carbon_TEGetStyleScrapHandle(TEHandle handle) CARBON_SYMBOL(TEGetStyleScrapHandle);
Handle carbon_TEGetStyleScrapHandle(TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || !state->styled) return NULL;
    long from = TE(handle)->selStart, to = TE(handle)->selEnd;
    long count = from == to ? 1 : carbon_TENumStyles(from, to, handle);
    Handle made = handle_new(2 + count * (long)sizeof(ScrpSTElement));
    if (!made) return NULL;
    *(int16_t *)*made = (int16_t)count;
    ScrpSTElement *elements = (ScrpSTElement *)(*made + 2);
    saved_port saved = enter(handle);
    int run = state->runCount ? run_at(state, from == to && from > 0 ? from - 1 : from) : 0;
    for (long index = 0; index < count; index++, run++) {
        TextStyle style = state->runCount ? state->runs[run].style : plain_style(handle);
        if (from == to && state->hasNull) style = state->nullStyle;
        long start = state->runCount && state->runs[run].start > from ? state->runs[run].start - from : 0;
        use_style(&style, false);
        FontInfo info = {9, 2, 0, 1};
        carbon_GetFontInfo(&info);
        elements[index] = (ScrpSTElement){(int32_t)start, (int16_t)(info.ascent + info.descent + info.leading), info.ascent, style.tsFont,
                                          style.tsFace, 0, style.tsSize, style.tsColor};
    }
    leave(saved);
    return made;
}

static void use_scrap(TEHandle handle, te_state *state, long from, long to, Handle styles) {
    if (!styles || !*styles || !state->styled) return;
    int16_t count = *(int16_t *)*styles;
    const ScrpSTElement *elements = (const ScrpSTElement *)(*styles + 2);
    if (handle_size(styles) < 2 + count * (long)sizeof *elements) return;
    for (int16_t index = 0; index < count; index++) {
        long start = from + elements[index].scrpStartChar, end = index + 1 < count ? from + elements[index + 1].scrpStartChar : to;
        if (end > to) end = to;
        TextStyle style = {elements[index].scrpFont, elements[index].scrpFace, 0, elements[index].scrpSize, elements[index].scrpColor};
        apply_style(handle, state, start, end, doAll, &style);
    }
}

void carbon_TEUseStyleScrap(long start, long end, Handle styles, Boolean draw, TEHandle handle) CARBON_SYMBOL(TEUseStyleScrap);
void carbon_TEUseStyleScrap(long start, long end, Handle styles, Boolean draw, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state) return;
    long length = TE(handle)->teLength;
    if (start < 0) start = 0;
    if (end > length) end = length;
    use_scrap(handle, state, start, end, styles);
    // Without redrawing the lines stay as they were, until TECalText.
    if (draw) {
        changed(handle);
        redraw(handle, NULL);
    }
}

/// Puts text in before the selection with the styles a style scrap gives it.
void carbon_TEStyleInsert(const void *text, long length, Handle styles, TEHandle handle) CARBON_SYMBOL(TEStyleInsert);
void carbon_TEStyleInsert(const void *text, long length, Handle styles, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || length <= 0 || !text) return;
    long at = TE(handle)->selStart;
    if (!replace(handle, at, at, text, length)) return;
    use_scrap(handle, state, at, at + length, styles);
    TE(handle)->selStart = (int16_t)(TE(handle)->selStart + length);
    TE(handle)->selEnd = (int16_t)(TE(handle)->selEnd + length);
    after_edit(handle);
}

/// A styled record's style record: kept for the program that keeps one;
/// the styles themselves are read and set with the calls above.
Handle carbon_TEGetStyleHandle(TEHandle handle) CARBON_SYMBOL(TEGetStyleHandle);
Handle carbon_TEGetStyleHandle(TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || !state->styled) return NULL;
    if (!state->styleHandle) state->styleHandle = handle_new(4);
    if (state->styleHandle && *state->styleHandle) *(int16_t *)*state->styleHandle = (int16_t)state->runCount;
    return state->styleHandle;
}

void carbon_TESetStyleHandle(Handle styles, TEHandle handle) CARBON_SYMBOL(TESetStyleHandle);
void carbon_TESetStyleHandle(Handle styles, TEHandle handle) {
    te_state *state = state_for(handle);
    if (state && state->styled) state->styleHandle = styles;
}

// MARK: - Text in a box

/// Draws text in a rectangle of the current port, in its font, broken into
/// lines and set left, centered or right.
void carbon_TETextBox(const void *text, long length, const Rect *box, int16_t just) CARBON_SYMBOL(TETextBox);
void carbon_TETextBox(const void *text, long length, const Rect *box, int16_t just) {
    if (!box || length < 0) return;
    TEHandle handle = carbon_TENew(box, box);
    if (!handle) return;
    TE(handle)->just = just;
    carbon_TESetText(text, length, handle);
    redraw(handle, NULL);
    carbon_TEDispose(handle);
}

// MARK: - Hooks

void carbon_TESetClickLoop(void *loop, TEHandle handle) CARBON_SYMBOL(TESetClickLoop);
void carbon_TESetClickLoop(void *loop, TEHandle handle) {
    if (state_for(handle)) TE(handle)->clickLoop = loop;
}

/// Swaps one of a record's hooks for the program's, giving back the one
/// there was. The hooks took their arguments in a 68K's registers: they
/// are kept, and TextEdit here measures and draws without calling them.
void carbon_TECustomHook(int16_t which, void **address, TEHandle handle) CARBON_SYMBOL(TECustomHook);
void carbon_TECustomHook(int16_t which, void **address, TEHandle handle) {
    te_state *state = state_for(handle);
    if (!state || !address || which < 0 || which > 15) return;
    void *was = state->hooks[which];
    state->hooks[which] = *address;
    *address = was;
}

static void *do_text_hook, *find_word_hook, *recalc_hook;
static uint8_t word_redraw;

void *carbon_TEGetDoTextHook(void) CARBON_SYMBOL(TEGetDoTextHook);
void *carbon_TEGetDoTextHook(void) { return do_text_hook; }
void carbon_TESetDoTextHook(void *value) CARBON_SYMBOL(TESetDoTextHook);
void carbon_TESetDoTextHook(void *value) { do_text_hook = value; }
void *carbon_TEGetFindWordHook(void) CARBON_SYMBOL(TEGetFindWordHook);
void *carbon_TEGetFindWordHook(void) { return find_word_hook; }
void carbon_TESetFindWordHook(void *value) CARBON_SYMBOL(TESetFindWordHook);
void carbon_TESetFindWordHook(void *value) { find_word_hook = value; }
void *carbon_TEGetRecalcHook(void) CARBON_SYMBOL(TEGetRecalcHook);
void *carbon_TEGetRecalcHook(void) { return recalc_hook; }
void carbon_TESetRecalcHook(void *value) CARBON_SYMBOL(TESetRecalcHook);
void carbon_TESetRecalcHook(void *value) { recalc_hook = value; }

uint8_t carbon_LMGetWordRedraw(void) CARBON_SYMBOL(LMGetWordRedraw);
uint8_t carbon_LMGetWordRedraw(void) { return word_redraw; }
void carbon_LMSetWordRedraw(uint8_t value) CARBON_SYMBOL(LMSetWordRedraw);
void carbon_LMSetWordRedraw(uint8_t value) { word_redraw = value; }

#define TE_UPP(Name)                                                               \
    void *carbon_New##Name##UPP(void *proc) CARBON_SYMBOL(New##Name##UPP);         \
    void *carbon_New##Name##UPP(void *proc) { return proc; }                       \
    void carbon_Dispose##Name##UPP(void *upp) CARBON_SYMBOL(Dispose##Name##UPP);   \
    void carbon_Dispose##Name##UPP(void *upp) { (void)upp; }

TE_UPP(CaretHook)
TE_UPP(DrawHook)
TE_UPP(EOLHook)
TE_UPP(HighHook)
TE_UPP(HitTestHook)
TE_UPP(NWidthHook)
TE_UPP(TEClickLoop)
TE_UPP(TEDoText)
TE_UPP(TEFindWord)
TE_UPP(TERecalc)
TE_UPP(TextWidthHook)
TE_UPP(WidthHook)

void carbon_InvokeCaretHookUPP(const Rect *rect, TERec *record, void *upp) CARBON_SYMBOL(InvokeCaretHookUPP);
void carbon_InvokeCaretHookUPP(const Rect *rect, TERec *record, void *upp) {
    if (upp) ((void (*)(const Rect *, TERec *))upp)(rect, record);
}

void carbon_InvokeHighHookUPP(const Rect *rect, TERec *record, void *upp) CARBON_SYMBOL(InvokeHighHookUPP);
void carbon_InvokeHighHookUPP(const Rect *rect, TERec *record, void *upp) {
    if (upp) ((void (*)(const Rect *, TERec *))upp)(rect, record);
}

void carbon_InvokeDrawHookUPP(uint16_t offset, uint16_t length, void *text, TERec *record, TEHandle handle, void *upp) CARBON_SYMBOL(InvokeDrawHookUPP);
void carbon_InvokeDrawHookUPP(uint16_t offset, uint16_t length, void *text, TERec *record, TEHandle handle, void *upp) {
    if (upp) ((void (*)(uint16_t, uint16_t, void *, TERec *, TEHandle))upp)(offset, length, text, record, handle);
}

Boolean carbon_InvokeEOLHookUPP(char character, TERec *record, TEHandle handle, void *upp) CARBON_SYMBOL(InvokeEOLHookUPP);
Boolean carbon_InvokeEOLHookUPP(char character, TERec *record, TEHandle handle, void *upp) {
    return upp ? ((Boolean (*)(char, TERec *, TEHandle))upp)(character, record, handle) : 0;
}

Boolean carbon_InvokeHitTestHookUPP(uint16_t runLength, uint16_t runOffset, uint16_t slop, void *text, TERec *record, TEHandle handle,
                                    uint16_t *pixelWidth, uint16_t *charOffset, Boolean *pixelInChar, void *upp) CARBON_SYMBOL(InvokeHitTestHookUPP);
Boolean carbon_InvokeHitTestHookUPP(uint16_t runLength, uint16_t runOffset, uint16_t slop, void *text, TERec *record, TEHandle handle,
                                    uint16_t *pixelWidth, uint16_t *charOffset, Boolean *pixelInChar, void *upp) {
    if (!upp) return 0;
    return ((Boolean (*)(uint16_t, uint16_t, uint16_t, void *, TERec *, TEHandle, uint16_t *, uint16_t *, Boolean *))upp)(
        runLength, runOffset, slop, text, record, handle, pixelWidth, charOffset, pixelInChar);
}

uint16_t carbon_InvokeNWidthHookUPP(uint16_t runLength, uint16_t runOffset, int16_t slop, int16_t direction, void *text, int16_t *lineStart,
                                    TERec *record, TEHandle handle, void *upp) CARBON_SYMBOL(InvokeNWidthHookUPP);
uint16_t carbon_InvokeNWidthHookUPP(uint16_t runLength, uint16_t runOffset, int16_t slop, int16_t direction, void *text, int16_t *lineStart,
                                    TERec *record, TEHandle handle, void *upp) {
    if (!upp) return 0;
    return ((uint16_t (*)(uint16_t, uint16_t, int16_t, int16_t, void *, int16_t *, TERec *, TEHandle))upp)(
        runLength, runOffset, slop, direction, text, lineStart, record, handle);
}

Boolean carbon_InvokeTEClickLoopUPP(TERec *record, void *upp) CARBON_SYMBOL(InvokeTEClickLoopUPP);
Boolean carbon_InvokeTEClickLoopUPP(TERec *record, void *upp) { return upp ? ((Boolean (*)(TERec *))upp)(record) : 1; }

void carbon_InvokeTEDoTextUPP(TERec *record, uint16_t first, uint16_t last, int16_t selector, CGrafPtr *port, int16_t *position, void *upp)
    CARBON_SYMBOL(InvokeTEDoTextUPP);
void carbon_InvokeTEDoTextUPP(TERec *record, uint16_t first, uint16_t last, int16_t selector, CGrafPtr *port, int16_t *position, void *upp) {
    if (upp) ((void (*)(TERec *, uint16_t, uint16_t, int16_t, CGrafPtr *, int16_t *))upp)(record, first, last, selector, port, position);
}

void carbon_InvokeTEFindWordUPP(uint16_t position, int16_t caller, TERec *record, TEHandle handle, uint16_t *start, uint16_t *end, void *upp)
    CARBON_SYMBOL(InvokeTEFindWordUPP);
void carbon_InvokeTEFindWordUPP(uint16_t position, int16_t caller, TERec *record, TEHandle handle, uint16_t *start, uint16_t *end, void *upp) {
    if (upp) ((void (*)(uint16_t, int16_t, TERec *, TEHandle, uint16_t *, uint16_t *))upp)(position, caller, record, handle, start, end);
}

void carbon_InvokeTERecalcUPP(TERec *record, uint16_t changeLength, uint16_t *lineStart, uint16_t *first, uint16_t *last, void *upp)
    CARBON_SYMBOL(InvokeTERecalcUPP);
void carbon_InvokeTERecalcUPP(TERec *record, uint16_t changeLength, uint16_t *lineStart, uint16_t *first, uint16_t *last, void *upp) {
    if (upp) ((void (*)(TERec *, uint16_t, uint16_t *, uint16_t *, uint16_t *))upp)(record, changeLength, lineStart, first, last);
}

uint16_t carbon_InvokeTextWidthHookUPP(uint16_t length, uint16_t offset, void *text, TERec *record, TEHandle handle, void *upp)
    CARBON_SYMBOL(InvokeTextWidthHookUPP);
uint16_t carbon_InvokeTextWidthHookUPP(uint16_t length, uint16_t offset, void *text, TERec *record, TEHandle handle, void *upp) {
    return upp ? ((uint16_t (*)(uint16_t, uint16_t, void *, TERec *, TEHandle))upp)(length, offset, text, record, handle) : 0;
}

uint16_t carbon_InvokeWidthHookUPP(uint16_t length, uint16_t offset, void *text, TERec *record, TEHandle handle, void *upp)
    CARBON_SYMBOL(InvokeWidthHookUPP);
uint16_t carbon_InvokeWidthHookUPP(uint16_t length, uint16_t offset, void *text, TERec *record, TEHandle handle, void *upp) {
    return upp ? ((uint16_t (*)(uint16_t, uint16_t, void *, TERec *, TEHandle))upp)(length, offset, text, record, handle) : 0;
}
