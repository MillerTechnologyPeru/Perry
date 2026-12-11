// The List Manager: a table of cells, each holding a program's bytes,
// drawn with QuickDraw in a rectangle of a window with scroll bars beside
// it. A list's record is the Mac's ListRec, behind a handle, for the
// programs that read its fields; the cells' data and which are selected
// are kept beside it. The standard definition draws a cell's bytes as
// text; a program's own (CreateCustomList) is sent the messages instead.

#include "PerryCarbon.h"

#include <stdlib.h>
#include <string.h>

#define FOUR(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

typedef Point Cell;
typedef Rect ListBounds;

#pragma pack(push, 2)
typedef struct {
    Rect rView;
    CGrafPtr port;
    Point indent, cellSize;
    ListBounds visible;
    ControlRef vScroll, hScroll;
    int8_t selFlags;
    Boolean lActive;
    int8_t lReserved, listFlags;
    int32_t clikTime;
    Point clikLoc, mouseLoc;
    void *lClickLoop;
    Cell lastClick;
    int32_t refCon;
    Handle listDefProc, userHandle;
    ListBounds dataBounds;
    Handle cells;
    int16_t maxIndex;
    int16_t cellArray[1];
} ListRec;
#pragma pack(pop)

typedef ListRec **ListHandle;

typedef struct {
    uint8_t *bytes;
    int16_t length;
    bool selected;
} cell_data;

typedef struct list {
    ListRec record;
    ListRec *master;   // what the handle points at
    WindowRef window;
    cell_data *data;   // rows × columns, a row after another
    int rows, columns;
    bool drawing, custom, grow;
    void *definition;
    Cell anchor;
    struct list *next;
} list;

enum { lDrawMsg = 1, lHiliteMsg = 2, lCloseMsg = 3, lInitMsg = 0 };
enum { lOnlyOne = 0x80, lExtendDrag = 0x40, lNoDisjoint = 0x20, lNoExtend = 0x10, lNoRect = 0x08, lUseSense = 0x04, lNoNilHilite = 0x02 };

static list *lists;

static list *list_from(ListHandle handle) {
    for (list *each = lists; each; each = each->next)
        if ((ListHandle)&each->master == handle) return each;
    return NULL;
}

void carbon_TextFont(int16_t font) CARBON_SYMBOL(TextFont);
void carbon_MoveTo(int16_t h, int16_t v) CARBON_SYMBOL(MoveTo);
void carbon_DrawText(const void *text, int16_t first, int16_t count) CARBON_SYMBOL(DrawText);
void carbon_GetFontInfo(FontInfo *info) CARBON_SYMBOL(GetFontInfo);
void carbon_EraseRect(const Rect *rect) CARBON_SYMBOL(EraseRect);
void carbon_InvertRect(const Rect *rect) CARBON_SYMBOL(InvertRect);
void carbon_ClipRect(const Rect *rect) CARBON_SYMBOL(ClipRect);
void carbon_GetClip(RgnHandle region) CARBON_SYMBOL(GetClip);
void carbon_SetClip(RgnHandle region) CARBON_SYMBOL(SetClip);
uint32_t carbon_TickCount(void) CARBON_SYMBOL(TickCount);
uint32_t carbon_GetDblTime(void) CARBON_SYMBOL(GetDblTime);
ControlRef carbon_NewControl(WindowRef window, const Rect *bounds, ConstStr255Param title, Boolean visible, int16_t value,
                             int16_t minimum, int16_t maximum, int16_t procID, long refCon) CARBON_SYMBOL(NewControl);
void carbon_DisposeControl(ControlRef control) CARBON_SYMBOL(DisposeControl);
void carbon_SetControlBounds(ControlRef control, const Rect *bounds) CARBON_SYMBOL(SetControlBounds);
Rect *carbon_GetControlBounds(ControlRef control, Rect *bounds) CARBON_SYMBOL(GetControlBounds);
void carbon_SetControl32BitValue(ControlRef control, int32_t value) CARBON_SYMBOL(SetControl32BitValue);
int32_t carbon_GetControl32BitValue(ControlRef control) CARBON_SYMBOL(GetControl32BitValue);
void carbon_SetControl32BitMaximum(ControlRef control, int32_t maximum) CARBON_SYMBOL(SetControl32BitMaximum);
void carbon_SetControlViewSize(ControlRef control, int32_t size) CARBON_SYMBOL(SetControlViewSize);
void carbon_SetControlReference(ControlRef control, long refCon) CARBON_SYMBOL(SetControlReference);
long carbon_GetControlReference(ControlRef control) CARBON_SYMBOL(GetControlReference);
int16_t carbon_TrackControl(ControlRef control, Point start, void *action) CARBON_SYMBOL(TrackControl);
int16_t carbon_TestControl(ControlRef control, Point point) CARBON_SYMBOL(TestControl);
void carbon_HiliteControl(ControlRef control, int16_t state) CARBON_SYMBOL(HiliteControl);
void carbon_SetControlDataHandle(ControlRef control, Handle data) CARBON_SYMBOL(SetControlDataHandle);
uint32_t carbon_GetCurrentKeyModifiers(void) CARBON_SYMBOL(GetCurrentKeyModifiers);

static Handle handle_new(long size) {
    Handle (*make)(long) = (Handle (*)(long))carbon_function(CORESERVICES, "_NewHandleClear");
    return make ? make(size) : NULL;
}

static void handle_resize(Handle handle, long size) {
    void (*resize)(Handle, long) = (void (*)(Handle, long))carbon_function(CORESERVICES, "_SetHandleSize");
    if (handle && resize) resize(handle, size);
}

static void handle_dispose(Handle handle) {
    void (*dispose)(Handle) = (void (*)(Handle))carbon_function(CORESERVICES, "_DisposeHandle");
    if (handle && dispose) dispose(handle);
}

// MARK: - Cells

static bool cell_valid(list *list, Cell cell) {
    const ListBounds *bounds = &list->record.dataBounds;
    return cell.v >= bounds->top && cell.v < bounds->bottom && cell.h >= bounds->left && cell.h < bounds->right;
}

static cell_data *cell_at(list *list, Cell cell) {
    if (!cell_valid(list, cell)) return NULL;
    return &list->data[(cell.v - list->record.dataBounds.top) * list->columns + (cell.h - list->record.dataBounds.left)];
}

/// The cells that show: from the first one in view, as many as fit, the
/// last of them perhaps in part.
static void set_visible(list *list, int16_t top, int16_t left) {
    ListRec *record = &list->record;
    int high = record->cellSize.v > 0 ? record->cellSize.v : 1, wide = record->cellSize.h > 0 ? record->cellSize.h : 1;
    int rows = (record->rView.bottom - record->rView.top + high - 1) / high;
    int columns = (record->rView.right - record->rView.left + wide - 1) / wide;
    int fullRows = (record->rView.bottom - record->rView.top) / high, fullColumns = (record->rView.right - record->rView.left) / wide;
    int lastTop = record->dataBounds.bottom - (fullRows > 0 ? fullRows : 1), lastLeft = record->dataBounds.right - (fullColumns > 0 ? fullColumns : 1);
    if (top > lastTop) top = (int16_t)lastTop;
    if (left > lastLeft) left = (int16_t)lastLeft;
    if (top < record->dataBounds.top) top = record->dataBounds.top;
    if (left < record->dataBounds.left) left = record->dataBounds.left;
    record->visible.top = top;
    record->visible.left = left;
    record->visible.bottom = (int16_t)(top + rows < record->dataBounds.bottom ? top + rows : record->dataBounds.bottom);
    record->visible.right = (int16_t)(left + columns < record->dataBounds.right ? left + columns : record->dataBounds.right);
    if (record->vScroll) {
        int most = list->rows - fullRows;
        carbon_SetControl32BitMaximum(record->vScroll, most > 0 ? most : 0);
        carbon_SetControlViewSize(record->vScroll, fullRows);
        carbon_SetControl32BitValue(record->vScroll, top - record->dataBounds.top);
    }
    if (record->hScroll) {
        int most = list->columns - fullColumns;
        carbon_SetControl32BitMaximum(record->hScroll, most > 0 ? most : 0);
        carbon_SetControlViewSize(record->hScroll, fullColumns);
        carbon_SetControl32BitValue(record->hScroll, left - record->dataBounds.left);
    }
}

static Rect cell_rect(list *list, Cell cell) {
    const ListRec *record = &list->record;
    Rect rect;
    rect.left = (int16_t)(record->rView.left + (cell.h - record->visible.left) * record->cellSize.h);
    rect.top = (int16_t)(record->rView.top + (cell.v - record->visible.top) * record->cellSize.v);
    rect.right = (int16_t)(rect.left + record->cellSize.h);
    rect.bottom = (int16_t)(rect.top + record->cellSize.v);
    return rect;
}

static bool cell_shows(list *list, Cell cell) {
    const ListBounds *visible = &list->record.visible;
    return cell.v >= visible->top && cell.v < visible->bottom && cell.h >= visible->left && cell.h < visible->right;
}

typedef void (*ListDefProc)(int16_t message, Boolean selected, Rect *rect, Cell cell, int16_t offset, int16_t length, ListHandle handle);

/// Where a cell's bytes are in all the cells' bytes, one after another.
static int16_t data_offset(list *list, cell_data *cell) {
    long offset = 0;
    for (cell_data *each = list->data; each < cell; each++) offset += each->length;
    return (int16_t)(offset > 32767 ? 32767 : offset);
}

/// All the cells' bytes in the handle the record has, as the definitions
/// that read the data themselves expect.
static void sync_data(list *list) {
    long total = 0;
    int count = list->rows * list->columns;
    for (int index = 0; index < count; index++) total += list->data[index].length;
    if (!list->record.cells) list->record.cells = handle_new(total);
    else handle_resize(list->record.cells, total);
    if (!list->record.cells || !*list->record.cells) return;
    char *out = *list->record.cells;
    for (int index = 0; index < count; index++) {
        if (list->data[index].length) memcpy(out, list->data[index].bytes, (size_t)list->data[index].length);
        out += list->data[index].length;
    }
}

static void draw_cell(list *list, Cell cell) {
    if (!list->drawing || !cell_shows(list, cell) || !list->record.port) return;
    cell_data *data = cell_at(list, cell);
    if (!data) return;
    CGrafPtr saved = carbon_current_port();
    carbon_SetPort(list->record.port);
    RgnHandle clip = carbon_region_new(&(Rect){0, 0, 0, 0});
    carbon_GetClip(clip);
    carbon_ClipRect(&list->record.rView);
    Rect rect = cell_rect(list, cell);
    bool selected = data->selected && list->record.lActive;
    if (list->custom) {
        sync_data(list);
        ((ListDefProc)list->definition)(lDrawMsg, selected, &rect, cell, data_offset(list, data), data->length, (ListHandle)&list->master);
    } else {
        carbon_EraseRect(&rect);
        if (data->length) {
            carbon_MoveTo((int16_t)(rect.left + list->record.indent.h), (int16_t)(rect.top + list->record.indent.v));
            carbon_DrawText(data->bytes, 0, data->length);
        }
        if (selected) carbon_InvertRect(&rect);
    }
    carbon_SetClip(clip);
    carbon_region_dispose(clip);
    carbon_SetPort(saved);
}

static void draw_all(list *list) {
    if (!list->drawing || !list->record.port) return;
    CGrafPtr saved = carbon_current_port();
    carbon_SetPort(list->record.port);
    RgnHandle clip = carbon_region_new(&(Rect){0, 0, 0, 0});
    carbon_GetClip(clip);
    carbon_ClipRect(&list->record.rView);
    carbon_EraseRect(&list->record.rView);
    carbon_SetClip(clip);
    carbon_region_dispose(clip);
    carbon_SetPort(saved);
    for (int16_t v = list->record.visible.top; v < list->record.visible.bottom; v++)
        for (int16_t h = list->record.visible.left; h < list->record.visible.right; h++) draw_cell(list, (Cell){v, h});
    if (list->window) carbon_port_flush(list->record.port);
}

static void select_cell(list *list, Cell cell, bool selected) {
    cell_data *data = cell_at(list, cell);
    if (!data || data->selected == selected) return;
    data->selected = selected;
    draw_cell(list, cell);
}

// MARK: - Making and disposing

/// The scroll bars go just outside the view, along its right and bottom.
static void place_scroll_bars(list *list) {
    const Rect *view = &list->record.rView;
    if (list->record.vScroll) {
        Rect bounds = {(int16_t)(view->top - 1), view->right, (int16_t)(view->bottom + 1), (int16_t)(view->right + 15)};
        carbon_SetControlBounds(list->record.vScroll, &bounds);
    }
    if (list->record.hScroll) {
        Rect bounds = {view->bottom, (int16_t)(view->left - 1), (int16_t)(view->bottom + 15), (int16_t)(view->right + 1)};
        carbon_SetControlBounds(list->record.hScroll, &bounds);
    }
}

static ListHandle list_new(const Rect *view, const ListBounds *bounds, Point cellSize, void *definition, WindowRef window, Boolean drawIt,
                           Boolean hasGrow, Boolean scrollHoriz, Boolean scrollVert) {
    if (!view || !bounds) return NULL;
    list *made = calloc(1, sizeof *made);
    if (!made) return NULL;
    made->master = &made->record;
    made->window = carbon_window_from(window);
    made->drawing = drawIt != 0;
    made->grow = hasGrow != 0;
    made->definition = definition;
    made->custom = definition != NULL;
    ListRec *record = &made->record;
    record->rView = *view;
    record->port = made->window ? made->window->port : carbon_current_port();
    record->dataBounds = *bounds;
    if (record->dataBounds.bottom < record->dataBounds.top) record->dataBounds.bottom = record->dataBounds.top;
    if (record->dataBounds.right < record->dataBounds.left) record->dataBounds.right = record->dataBounds.left;
    made->rows = record->dataBounds.bottom - record->dataBounds.top;
    made->columns = record->dataBounds.right - record->dataBounds.left;
    made->data = calloc((size_t)(made->rows * made->columns) + 1, sizeof *made->data);
    if (!made->data) { free(made); return NULL; }
    // The cells are a line of the port's font high, and share the view's
    // width, unless the program gives a size.
    CGrafPtr saved = carbon_current_port();
    if (record->port) carbon_SetPort(record->port);
    FontInfo info = {9, 2, 0, 0};
    carbon_GetFontInfo(&info);
    carbon_SetPort(saved);
    record->cellSize = cellSize;
    if (record->cellSize.v <= 0) record->cellSize.v = (int16_t)(info.ascent + info.descent + info.leading);
    if (record->cellSize.v <= 0) record->cellSize.v = 16;
    if (record->cellSize.h <= 0) record->cellSize.h = (int16_t)((view->right - view->left) / (made->columns > 0 ? made->columns : 1));
    if (record->cellSize.h <= 0) record->cellSize.h = 1;
    record->indent = (Point){(int16_t)(info.ascent + (record->cellSize.v - (info.ascent + info.descent)) / 2), 4};
    record->lActive = 1;
    record->lastClick = (Cell){-1, -1};
    made->anchor = (Cell){-1, -1};
    if (made->window && scrollVert) record->vScroll = carbon_NewControl(made->window, view, (ConstStr255Param) "", 1, 0, 0, 0, 16, 0);
    if (made->window && scrollHoriz) record->hScroll = carbon_NewControl(made->window, view, (ConstStr255Param) "", 1, 0, 0, 0, 16, 0);
    if (record->vScroll) carbon_SetControlReference(record->vScroll, (long)(intptr_t)&made->master);
    if (record->hScroll) carbon_SetControlReference(record->hScroll, (long)(intptr_t)&made->master);
    place_scroll_bars(made);
    made->next = lists;
    lists = made;
    set_visible(made, record->dataBounds.top, record->dataBounds.left);
    if (made->custom) ((ListDefProc)definition)(lInitMsg, 0, NULL, (Cell){0, 0}, 0, 0, (ListHandle)&made->master);
    draw_all(made);
    return (ListHandle)&made->master;
}

ListHandle carbon_LNew(const Rect *view, const ListBounds *bounds, Point cellSize, int16_t proc, WindowRef window, Boolean drawIt,
                       Boolean hasGrow, Boolean scrollHoriz, Boolean scrollVert) CARBON_SYMBOL(LNew);
ListHandle carbon_LNew(const Rect *view, const ListBounds *bounds, Point cellSize, int16_t proc, WindowRef window, Boolean drawIt,
                       Boolean hasGrow, Boolean scrollHoriz, Boolean scrollVert) {
    (void)proc;   // the 'LDEF' resources are 68K code: every list is drawn as the standard one is
    return list_new(view, bounds, cellSize, NULL, window, drawIt, hasGrow, scrollHoriz, scrollVert);
}

typedef struct { uint32_t type; void *definition; } ListDefSpec;

OSStatus carbon_CreateCustomList(const Rect *view, const ListBounds *bounds, Point cellSize, const ListDefSpec *spec, WindowRef window,
                                 Boolean drawIt, Boolean hasGrow, Boolean scrollHoriz, Boolean scrollVert, ListHandle *out) CARBON_SYMBOL(CreateCustomList);
OSStatus carbon_CreateCustomList(const Rect *view, const ListBounds *bounds, Point cellSize, const ListDefSpec *spec, WindowRef window,
                                 Boolean drawIt, Boolean hasGrow, Boolean scrollHoriz, Boolean scrollVert, ListHandle *out) {
    if (!view || !bounds || !out) return paramErr;
    // kListDefUserProcType is a procedure; the standard text list (1) has none.
    void *definition = spec && spec->type == 0 ? spec->definition : NULL;
    *out = list_new(view, bounds, cellSize, definition, window, drawIt, hasGrow, scrollHoriz, scrollVert);
    return *out ? noErr : memFullErr;
}

void carbon_LDispose(ListHandle handle) CARBON_SYMBOL(LDispose);
void carbon_LDispose(ListHandle handle) {
    list *found = list_from(handle);
    if (!found) return;
    if (found->custom) ((ListDefProc)found->definition)(lCloseMsg, 0, NULL, (Cell){0, 0}, 0, 0, handle);
    for (list **link = &lists; *link; link = &(*link)->next)
        if (*link == found) { *link = found->next; break; }
    if (found->record.vScroll) carbon_DisposeControl(found->record.vScroll);
    if (found->record.hScroll) carbon_DisposeControl(found->record.hScroll);
    for (int index = 0; index < found->rows * found->columns; index++) free(found->data[index].bytes);
    free(found->data);
    handle_dispose(found->record.cells);
    free(found);
}

/// A list in a control: the list's view is the control's bounds, less the
/// scroll bars it has, and the control's data is the list's handle.
OSStatus carbon_CreateListBoxControl(WindowRef window, const Rect *bounds, Boolean autoSize, int16_t rows, int16_t columns, Boolean horizScroll,
                                     Boolean vertScroll, int16_t cellHeight, int16_t cellWidth, Boolean hasGrow, const ListDefSpec *spec,
                                     ControlRef *out) CARBON_SYMBOL(CreateListBoxControl);
OSStatus carbon_CreateListBoxControl(WindowRef window, const Rect *bounds, Boolean autoSize, int16_t rows, int16_t columns, Boolean horizScroll,
                                     Boolean vertScroll, int16_t cellHeight, int16_t cellWidth, Boolean hasGrow, const ListDefSpec *spec,
                                     ControlRef *out) {
    if (!(window = carbon_window_from(window)) || !bounds || !out) return paramErr;
    Rect view = *bounds;
    if (vertScroll) view.right = (int16_t)(view.right - 15);
    if (horizScroll) view.bottom = (int16_t)(view.bottom - 15);
    if (autoSize && cellHeight > 0) view.bottom = (int16_t)(view.top + (view.bottom - view.top) / cellHeight * cellHeight);
    ListBounds data = {0, 0, rows, columns > 0 ? columns : 1};
    ListHandle made = NULL;
    OSStatus status = carbon_CreateCustomList(&view, &data, (Point){cellHeight, cellWidth}, spec, window, 1, hasGrow, horizScroll, vertScroll, &made);
    if (status != noErr) return status;
    *out = carbon_control_new(window, NULL, SEND(SEND(CLASS("NSView"), "alloc"), "init"), bounds, FOUR('l', 'b', 'o', 'x'));
    if (!*out) { carbon_LDispose(made); return memFullErr; }
    carbon_SetControlDataHandle(*out, (Handle)made);
    return noErr;
}

// MARK: - Rows and columns

/// Makes the table a new size, keeping each old cell at its row and column
/// moved by where rows or columns were put in or taken out.
static bool reshape(list *list, int rows, int columns, int rowAt, int rowDelta, int columnAt, int columnDelta) {
    cell_data *data = calloc((size_t)(rows * columns) + 1, sizeof *data);
    if (!data) return false;
    for (int row = 0; row < list->rows; row++)
        for (int column = 0; column < list->columns; column++) {
            cell_data *old = &list->data[row * list->columns + column];
            int toRow = row, toColumn = column;
            bool gone = false;
            if (rowDelta > 0 && row >= rowAt) toRow += rowDelta;
            if (rowDelta < 0) { if (row >= rowAt && row < rowAt - rowDelta) gone = true; else if (row >= rowAt) toRow += rowDelta; }
            if (columnDelta > 0 && column >= columnAt) toColumn += columnDelta;
            if (columnDelta < 0) { if (column >= columnAt && column < columnAt - columnDelta) gone = true; else if (column >= columnAt) toColumn += columnDelta; }
            if (gone || toRow >= rows || toColumn >= columns) free(old->bytes);
            else data[toRow * columns + toColumn] = *old;
        }
    free(list->data);
    list->data = data;
    list->rows = rows;
    list->columns = columns;
    list->record.dataBounds.bottom = (int16_t)(list->record.dataBounds.top + rows);
    list->record.dataBounds.right = (int16_t)(list->record.dataBounds.left + columns);
    set_visible(list, list->record.visible.top, list->record.visible.left);
    draw_all(list);
    return true;
}

/// Adds rows before a row, or at the end if there is no such row. The row
/// the first of them is.
int16_t carbon_LAddRow(int16_t count, int16_t row, ListHandle handle) CARBON_SYMBOL(LAddRow);
int16_t carbon_LAddRow(int16_t count, int16_t row, ListHandle handle) {
    list *found = list_from(handle);
    if (!found || count <= 0) return row;
    const ListBounds *bounds = &found->record.dataBounds;
    if (row < bounds->top) row = bounds->top;
    if (row > bounds->bottom) row = bounds->bottom;
    if (found->rows + count > 32767) return row;
    reshape(found, found->rows + count, found->columns, row - bounds->top, count, 0, 0);
    return row;
}

int16_t carbon_LAddColumn(int16_t count, int16_t column, ListHandle handle) CARBON_SYMBOL(LAddColumn);
int16_t carbon_LAddColumn(int16_t count, int16_t column, ListHandle handle) {
    list *found = list_from(handle);
    if (!found || count <= 0) return column;
    const ListBounds *bounds = &found->record.dataBounds;
    if (column < bounds->left) column = bounds->left;
    if (column > bounds->right) column = bounds->right;
    if (found->columns + count > 32767) return column;
    reshape(found, found->rows, found->columns + count, 0, 0, column - bounds->left, count);
    return column;
}

/// Takes rows out from a row on; all of them for a count of 0.
void carbon_LDelRow(int16_t count, int16_t row, ListHandle handle) CARBON_SYMBOL(LDelRow);
void carbon_LDelRow(int16_t count, int16_t row, ListHandle handle) {
    list *found = list_from(handle);
    if (!found) return;
    const ListBounds *bounds = &found->record.dataBounds;
    if (count == 0) { row = bounds->top; count = (int16_t)found->rows; }
    if (count < 0 || row < bounds->top || row >= bounds->bottom) return;
    if (row + count > bounds->bottom) count = (int16_t)(bounds->bottom - row);
    reshape(found, found->rows - count, found->columns, row - bounds->top, -count, 0, 0);
}

void carbon_LDelColumn(int16_t count, int16_t column, ListHandle handle) CARBON_SYMBOL(LDelColumn);
void carbon_LDelColumn(int16_t count, int16_t column, ListHandle handle) {
    list *found = list_from(handle);
    if (!found) return;
    const ListBounds *bounds = &found->record.dataBounds;
    if (count == 0) { column = bounds->left; count = (int16_t)found->columns; }
    if (count < 0 || column < bounds->left || column >= bounds->right) return;
    if (column + count > bounds->right) count = (int16_t)(bounds->right - column);
    reshape(found, found->rows, found->columns - count, 0, 0, column - bounds->left, -count);
}

// MARK: - Cells' data

void carbon_LSetCell(const void *bytes, int16_t length, Cell cell, ListHandle handle) CARBON_SYMBOL(LSetCell);
void carbon_LSetCell(const void *bytes, int16_t length, Cell cell, ListHandle handle) {
    list *found = list_from(handle);
    cell_data *data = found ? cell_at(found, cell) : NULL;
    if (!data || length < 0) return;
    uint8_t *copy = length ? malloc((size_t)length) : NULL;
    if (length && !copy) return;
    if (length) memcpy(copy, bytes, (size_t)length);
    free(data->bytes);
    data->bytes = copy;
    data->length = length;
    draw_cell(found, cell);
    if (found->drawing && found->window) carbon_port_flush(found->record.port);
}

void carbon_LAddToCell(const void *bytes, int16_t length, Cell cell, ListHandle handle) CARBON_SYMBOL(LAddToCell);
void carbon_LAddToCell(const void *bytes, int16_t length, Cell cell, ListHandle handle) {
    list *found = list_from(handle);
    cell_data *data = found ? cell_at(found, cell) : NULL;
    if (!data || length <= 0 || data->length + (long)length > 32767) return;
    uint8_t *grown = realloc(data->bytes, (size_t)(data->length + length));
    if (!grown) return;
    memcpy(grown + data->length, bytes, (size_t)length);
    data->bytes = grown;
    data->length = (int16_t)(data->length + length);
    draw_cell(found, cell);
    if (found->drawing && found->window) carbon_port_flush(found->record.port);
}

void carbon_LClrCell(Cell cell, ListHandle handle) CARBON_SYMBOL(LClrCell);
void carbon_LClrCell(Cell cell, ListHandle handle) { carbon_LSetCell(NULL, 0, cell, handle); }

/// Copies a cell's bytes: as many as there is room for, which is said in
/// the length going in, and how many there were coming out.
void carbon_LGetCell(void *bytes, int16_t *length, Cell cell, ListHandle handle) CARBON_SYMBOL(LGetCell);
void carbon_LGetCell(void *bytes, int16_t *length, Cell cell, ListHandle handle) {
    list *found = list_from(handle);
    cell_data *data = found ? cell_at(found, cell) : NULL;
    if (!length) return;
    if (!data) { *length = 0; return; }
    if (*length > data->length) *length = data->length;
    if (*length < 0) *length = 0;
    if (bytes && *length) memcpy(bytes, data->bytes, (size_t)*length);
}

void carbon_LGetCellDataLocation(int16_t *offset, int16_t *length, Cell cell, ListHandle handle) CARBON_SYMBOL(LGetCellDataLocation);
void carbon_LGetCellDataLocation(int16_t *offset, int16_t *length, Cell cell, ListHandle handle) {
    list *found = list_from(handle);
    cell_data *data = found ? cell_at(found, cell) : NULL;
    if (offset) *offset = data ? data_offset(found, data) : -1;
    if (length) *length = data ? data->length : -1;
    if (data) sync_data(found);
}

/// The cell after one, along its row, down its column, or along and then
/// down to the next row's start. False when there is none.
Boolean carbon_LNextCell(Boolean hNext, Boolean vNext, Cell *cell, ListHandle handle) CARBON_SYMBOL(LNextCell);
Boolean carbon_LNextCell(Boolean hNext, Boolean vNext, Cell *cell, ListHandle handle) {
    list *found = list_from(handle);
    if (!found || !cell) return 0;
    const ListBounds *bounds = &found->record.dataBounds;
    Cell next = *cell;
    if (hNext) {
        next.h++;
        if (next.h >= bounds->right) {
            if (!vNext) return 0;
            next.h = bounds->left;
            next.v++;
        }
    } else if (vNext) next.v++;
    else return 0;
    if (!cell_valid(found, next)) return 0;
    *cell = next;
    return 1;
}

/// Whether a cell is selected; or, looking on from it, the next that is.
Boolean carbon_LGetSelect(Boolean next, Cell *cell, ListHandle handle) CARBON_SYMBOL(LGetSelect);
Boolean carbon_LGetSelect(Boolean next, Cell *cell, ListHandle handle) {
    list *found = list_from(handle);
    if (!found || !cell) return 0;
    if (!next) {
        cell_data *data = cell_at(found, *cell);
        return data && data->selected;
    }
    const ListBounds *bounds = &found->record.dataBounds;
    Cell at = *cell;
    if (at.v < bounds->top) at = (Cell){bounds->top, bounds->left};
    if (at.h < bounds->left) at.h = bounds->left;
    for (; at.v < bounds->bottom; at.v++, at.h = bounds->left)
        for (; at.h < bounds->right; at.h++) {
            cell_data *data = cell_at(found, at);
            if (data && data->selected) {
                *cell = at;
                return 1;
            }
        }
    return 0;
}

void carbon_LSetSelect(Boolean selected, Cell cell, ListHandle handle) CARBON_SYMBOL(LSetSelect);
void carbon_LSetSelect(Boolean selected, Cell cell, ListHandle handle) {
    list *found = list_from(handle);
    if (!found) return;
    select_cell(found, cell, selected != 0);
    if (found->drawing && found->window) carbon_port_flush(found->record.port);
}

/// Looks for a cell whose bytes match, from a cell on: by the program's
/// own comparison, which answers 0 for a match, or as text without regard
/// to case.
Boolean carbon_LSearch(const void *bytes, int16_t length, void *search, Cell *cell, ListHandle handle) CARBON_SYMBOL(LSearch);
Boolean carbon_LSearch(const void *bytes, int16_t length, void *search, Cell *cell, ListHandle handle) {
    list *found = list_from(handle);
    if (!found || !cell || length < 0) return 0;
    const ListBounds *bounds = &found->record.dataBounds;
    Cell at = *cell;
    if (at.v < bounds->top) at = (Cell){bounds->top, bounds->left};
    if (at.h < bounds->left) at.h = bounds->left;
    for (; at.v < bounds->bottom; at.v++, at.h = bounds->left)
        for (; at.h < bounds->right; at.h++) {
            cell_data *data = cell_at(found, at);
            bool match;
            if (search) match = ((int16_t (*)(const void *, const void *, int16_t, int16_t))search)(data->bytes, bytes, data->length, length) == 0;
            else {
                match = data->length == length;
                for (int16_t index = 0; match && index < length; index++) {
                    uint8_t a = data->bytes[index], b = ((const uint8_t *)bytes)[index];
                    if (a >= 'a' && a <= 'z') a = (uint8_t)(a - 32);
                    if (b >= 'a' && b <= 'z') b = (uint8_t)(b - 32);
                    match = a == b;
                }
            }
            if (match) {
                *cell = at;
                return 1;
            }
        }
    return 0;
}

// MARK: - Showing

/// A cell's rectangle in its port, which for a cell scrolled out of view
/// is outside the list's: empty for a cell the list doesn't have.
void carbon_LRect(Rect *rect, Cell cell, ListHandle handle) CARBON_SYMBOL(LRect);
void carbon_LRect(Rect *rect, Cell cell, ListHandle handle) {
    list *found = list_from(handle);
    if (!rect) return;
    *rect = found && cell_valid(found, cell) ? cell_rect(found, cell) : (Rect){0, 0, 0, 0};
}

void carbon_LDraw(Cell cell, ListHandle handle) CARBON_SYMBOL(LDraw);
void carbon_LDraw(Cell cell, ListHandle handle) {
    list *found = list_from(handle);
    if (!found) return;
    draw_cell(found, cell);
    if (found->drawing && found->window) carbon_port_flush(found->record.port);
}

void carbon_LUpdate(RgnHandle region, ListHandle handle) CARBON_SYMBOL(LUpdate);
void carbon_LUpdate(RgnHandle region, ListHandle handle) {
    (void)region;
    list *found = list_from(handle);
    if (found) draw_all(found);
}

void carbon_LSetDrawingMode(Boolean drawIt, ListHandle handle) CARBON_SYMBOL(LSetDrawingMode);
void carbon_LSetDrawingMode(Boolean drawIt, ListHandle handle) {
    list *found = list_from(handle);
    if (found) found->drawing = drawIt != 0;
}

/// An active list shows which of its cells are selected, and its scroll
/// bars can be used.
void carbon_LActivate(Boolean active, ListHandle handle) CARBON_SYMBOL(LActivate);
void carbon_LActivate(Boolean active, ListHandle handle) {
    list *found = list_from(handle);
    if (!found || found->record.lActive == (active != 0)) return;
    found->record.lActive = active != 0;
    if (found->record.vScroll) carbon_HiliteControl(found->record.vScroll, active ? 0 : 255);
    if (found->record.hScroll) carbon_HiliteControl(found->record.hScroll, active ? 0 : 255);
    draw_all(found);
}

void carbon_LScroll(int16_t columns, int16_t rows, ListHandle handle) CARBON_SYMBOL(LScroll);
void carbon_LScroll(int16_t columns, int16_t rows, ListHandle handle) {
    list *found = list_from(handle);
    if (!found) return;
    Rect before = found->record.visible;
    set_visible(found, (int16_t)(before.top + rows), (int16_t)(before.left + columns));
    if (before.top != found->record.visible.top || before.left != found->record.visible.left) draw_all(found);
}

/// Scrolls so the first selected cell is at the view's top left, if it
/// isn't in view.
void carbon_LAutoScroll(ListHandle handle) CARBON_SYMBOL(LAutoScroll);
void carbon_LAutoScroll(ListHandle handle) {
    list *found = list_from(handle);
    if (!found) return;
    Cell cell = {found->record.dataBounds.top, found->record.dataBounds.left};
    if (!carbon_LGetSelect(1, &cell, handle)) return;
    Rect rect = cell_rect(found, cell);
    const Rect *view = &found->record.rView;
    if (cell_shows(found, cell) && rect.bottom <= view->bottom && rect.right <= view->right) return;
    carbon_LScroll((int16_t)(cell.h - found->record.visible.left), (int16_t)(cell.v - found->record.visible.top), handle);
}

void carbon_LSize(int16_t width, int16_t height, ListHandle handle) CARBON_SYMBOL(LSize);
void carbon_LSize(int16_t width, int16_t height, ListHandle handle) {
    list *found = list_from(handle);
    if (!found) return;
    found->record.rView.right = (int16_t)(found->record.rView.left + width);
    found->record.rView.bottom = (int16_t)(found->record.rView.top + height);
    place_scroll_bars(found);
    set_visible(found, found->record.visible.top, found->record.visible.left);
    draw_all(found);
}

void carbon_LCellSize(Point size, ListHandle handle) CARBON_SYMBOL(LCellSize);
void carbon_LCellSize(Point size, ListHandle handle) {
    list *found = list_from(handle);
    if (!found) return;
    if (size.h > 0) found->record.cellSize.h = size.h;
    if (size.v > 0) found->record.cellSize.v = size.v;
    set_visible(found, found->record.visible.top, found->record.visible.left);
    draw_all(found);
}

// MARK: - Clicks

static void scroll_action(ControlRef control, int16_t part) {
    ListHandle handle = (ListHandle)(intptr_t)carbon_GetControlReference(control);
    list *found = list_from(handle);
    if (!found) return;
    bool upright = control == found->record.vScroll;
    const ListBounds *visible = &found->record.visible;
    int page = upright ? visible->bottom - visible->top - 1 : visible->right - visible->left - 1;
    if (page < 1) page = 1;
    int by = part == 20 ? -1 : part == 21 ? 1 : part == 22 ? -page : part == 23 ? page : 0;
    if (part == 129) {
        // The knob says where the view is.
        int32_t value = carbon_GetControl32BitValue(control);
        by = value - (upright ? visible->top - found->record.dataBounds.top : visible->left - found->record.dataBounds.left);
    }
    if (by) carbon_LScroll(upright ? 0 : (int16_t)by, upright ? (int16_t)by : 0, handle);
}

static void deselect_all_but(list *list, Cell keep) {
    for (int row = 0; row < list->rows; row++)
        for (int column = 0; column < list->columns; column++) {
            Cell cell = {(int16_t)(list->record.dataBounds.top + row), (int16_t)(list->record.dataBounds.left + column)};
            if (cell.v != keep.v || cell.h != keep.h) select_cell(list, cell, false);
        }
}

/// Selects the cells in the rectangle two cells are corners of, and no others.
static void select_range(list *list, Cell from, Cell to) {
    int16_t top = from.v < to.v ? from.v : to.v, bottom = from.v < to.v ? to.v : from.v;
    int16_t left = from.h < to.h ? from.h : to.h, right = from.h < to.h ? to.h : from.h;
    for (int row = 0; row < list->rows; row++)
        for (int column = 0; column < list->columns; column++) {
            Cell cell = {(int16_t)(list->record.dataBounds.top + row), (int16_t)(list->record.dataBounds.left + column)};
            select_cell(list, cell, cell.v >= top && cell.v <= bottom && cell.h >= left && cell.h <= right);
        }
}

static bool cell_for(list *list, Point point, Cell *cell) {
    const ListRec *record = &list->record;
    if (point.h < record->rView.left || point.h >= record->rView.right || point.v < record->rView.top || point.v >= record->rView.bottom) return false;
    cell->h = (int16_t)(record->visible.left + (point.h - record->rView.left) / record->cellSize.h);
    cell->v = (int16_t)(record->visible.top + (point.v - record->rView.top) / record->cellSize.v);
    return cell_valid(list, *cell);
}

/// A click in a list or its scroll bars, followed until the button comes
/// up: one cell is selected, or with Shift the cells from the last one to
/// here, or with Command this one is added or taken away; a drag takes the
/// selection with it. True for the second click of a double click.
Boolean carbon_LClick(Point point, uint16_t modifiers, ListHandle handle) CARBON_SYMBOL(LClick);
Boolean carbon_LClick(Point point, uint16_t modifiers, ListHandle handle) {
    list *found = list_from(handle);
    if (!found) return 0;
    ListRec *record = &found->record;
    record->clikLoc = point;
    for (int bar = 0; bar < 2; bar++) {
        ControlRef control = bar ? record->hScroll : record->vScroll;
        if (control && carbon_TestControl(control, point)) {
            carbon_TrackControl(control, point, (void *)scroll_action);
            scroll_action(control, 129);
            return 0;
        }
    }
    Cell cell;
    if (!cell_for(found, point, &cell)) return 0;
    uint8_t flags = (uint8_t)record->selFlags;
    bool one = flags & lOnlyOne, shift = !one && (modifiers & 0x0200) && !(flags & lNoExtend);
    bool command = !one && (modifiers & 0x0100);
    uint32_t now = carbon_TickCount();
    bool twice = cell.v == record->lastClick.v && cell.h == record->lastClick.h && now - (uint32_t)record->clikTime <= carbon_GetDblTime();
    cell_data *data = cell_at(found, cell);
    bool adding = !(data && data->selected);
    if (command) select_cell(found, cell, adding);
    else if (shift && cell_valid(found, found->anchor)) select_range(found, found->anchor, cell);
    else {
        deselect_all_but(found, cell);
        select_cell(found, cell, true);
        found->anchor = cell;
    }
    if (found->window) carbon_port_flush(record->port);
    // The drag: the selection follows the mouse, scrolling at the view's edges.
    Point global, mouse = point;
    Cell last = cell;
    while (carbon_track_mouse(&global)) {
        if (found->window) mouse = (Point){(int16_t)(global.v - found->window->bounds.top), (int16_t)(global.h - found->window->bounds.left)};
        record->mouseLoc = mouse;
        if (record->lClickLoop && !((Boolean (*)(void))record->lClickLoop)()) break;
        if (mouse.v < record->rView.top) carbon_LScroll(0, -1, handle);
        else if (mouse.v >= record->rView.bottom) carbon_LScroll(0, 1, handle);
        if (mouse.h < record->rView.left) carbon_LScroll(-1, 0, handle);
        else if (mouse.h >= record->rView.right) carbon_LScroll(1, 0, handle);
        Point inside = mouse;
        if (inside.v < record->rView.top) inside.v = record->rView.top;
        if (inside.v >= record->rView.bottom) inside.v = (int16_t)(record->rView.bottom - 1);
        if (inside.h < record->rView.left) inside.h = record->rView.left;
        if (inside.h >= record->rView.right) inside.h = (int16_t)(record->rView.right - 1);
        Cell over;
        if (!cell_for(found, inside, &over) || (over.v == last.v && over.h == last.h)) continue;
        last = over;
        if (command) select_cell(found, over, adding);
        else if (one || (flags & lNoRect) || !(shift || (flags & lExtendDrag))) {
            deselect_all_but(found, over);
            select_cell(found, over, true);
            found->anchor = over;
        } else select_range(found, found->anchor, over);
        if (found->window) carbon_port_flush(record->port);
    }
    record->lastClick = last;
    record->clikTime = (int32_t)now;
    return twice && last.v == cell.v && last.h == cell.h;
}

Cell carbon_LLastClick(ListHandle handle) CARBON_SYMBOL(LLastClick);
Cell carbon_LLastClick(ListHandle handle) {
    list *found = list_from(handle);
    return found ? found->record.lastClick : (Cell){-1, -1};
}

// MARK: - The record's fields

#define LIST_OR(value)                  \
    list *found = list_from(handle);    \
    if (!found) return value

Boolean carbon_GetListActive(ListHandle handle) CARBON_SYMBOL(GetListActive);
Boolean carbon_GetListActive(ListHandle handle) { LIST_OR(0); return found->record.lActive; }

Point *carbon_GetListCellIndent(ListHandle handle, Point *indent) CARBON_SYMBOL(GetListCellIndent);
Point *carbon_GetListCellIndent(ListHandle handle, Point *indent) { LIST_OR(indent); if (indent) *indent = found->record.indent; return indent; }

Point *carbon_GetListCellSize(ListHandle handle, Point *size) CARBON_SYMBOL(GetListCellSize);
Point *carbon_GetListCellSize(ListHandle handle, Point *size) { LIST_OR(size); if (size) *size = found->record.cellSize; return size; }

Point *carbon_GetListClickLocation(ListHandle handle, Point *click) CARBON_SYMBOL(GetListClickLocation);
Point *carbon_GetListClickLocation(ListHandle handle, Point *click) { LIST_OR(click); if (click) *click = found->record.clikLoc; return click; }

Point *carbon_GetListMouseLocation(ListHandle handle, Point *mouse) CARBON_SYMBOL(GetListMouseLocation);
Point *carbon_GetListMouseLocation(ListHandle handle, Point *mouse) { LIST_OR(mouse); if (mouse) *mouse = found->record.mouseLoc; return mouse; }

void *carbon_GetListClickLoop(ListHandle handle) CARBON_SYMBOL(GetListClickLoop);
void *carbon_GetListClickLoop(ListHandle handle) { LIST_OR(NULL); return found->record.lClickLoop; }

int32_t carbon_GetListClickTime(ListHandle handle) CARBON_SYMBOL(GetListClickTime);
int32_t carbon_GetListClickTime(ListHandle handle) { LIST_OR(0); return found->record.clikTime; }

ListBounds *carbon_GetListDataBounds(ListHandle handle, ListBounds *bounds) CARBON_SYMBOL(GetListDataBounds);
ListBounds *carbon_GetListDataBounds(ListHandle handle, ListBounds *bounds) { LIST_OR(bounds); if (bounds) *bounds = found->record.dataBounds; return bounds; }

Handle carbon_GetListDataHandle(ListHandle handle) CARBON_SYMBOL(GetListDataHandle);
Handle carbon_GetListDataHandle(ListHandle handle) { LIST_OR(NULL); sync_data(found); return found->record.cells; }

Handle carbon_GetListDefinition(ListHandle handle) CARBON_SYMBOL(GetListDefinition);
Handle carbon_GetListDefinition(ListHandle handle) { LIST_OR(NULL); return found->record.listDefProc; }

uint32_t carbon_GetListFlags(ListHandle handle) CARBON_SYMBOL(GetListFlags);
uint32_t carbon_GetListFlags(ListHandle handle) { LIST_OR(0); return (uint8_t)found->record.listFlags; }

uint32_t carbon_GetListSelectionFlags(ListHandle handle) CARBON_SYMBOL(GetListSelectionFlags);
uint32_t carbon_GetListSelectionFlags(ListHandle handle) { LIST_OR(0); return (uint8_t)found->record.selFlags; }

ControlRef carbon_GetListHorizontalScrollBar(ListHandle handle) CARBON_SYMBOL(GetListHorizontalScrollBar);
ControlRef carbon_GetListHorizontalScrollBar(ListHandle handle) { LIST_OR(NULL); return found->record.hScroll; }

ControlRef carbon_GetListVerticalScrollBar(ListHandle handle) CARBON_SYMBOL(GetListVerticalScrollBar);
ControlRef carbon_GetListVerticalScrollBar(ListHandle handle) { LIST_OR(NULL); return found->record.vScroll; }

CGrafPtr carbon_GetListPort(ListHandle handle) CARBON_SYMBOL(GetListPort);
CGrafPtr carbon_GetListPort(ListHandle handle) { LIST_OR(NULL); return found->record.port; }

int32_t carbon_GetListRefCon(ListHandle handle) CARBON_SYMBOL(GetListRefCon);
int32_t carbon_GetListRefCon(ListHandle handle) { LIST_OR(0); return found->record.refCon; }

Handle carbon_GetListUserHandle(ListHandle handle) CARBON_SYMBOL(GetListUserHandle);
Handle carbon_GetListUserHandle(ListHandle handle) { LIST_OR(NULL); return found->record.userHandle; }

Rect *carbon_GetListViewBounds(ListHandle handle, Rect *view) CARBON_SYMBOL(GetListViewBounds);
Rect *carbon_GetListViewBounds(ListHandle handle, Rect *view) { LIST_OR(view); if (view) *view = found->record.rView; return view; }

ListBounds *carbon_GetListVisibleCells(ListHandle handle, ListBounds *visible) CARBON_SYMBOL(GetListVisibleCells);
ListBounds *carbon_GetListVisibleCells(ListHandle handle, ListBounds *visible) { LIST_OR(visible); if (visible) *visible = found->record.visible; return visible; }

void carbon_SetListCellIndent(ListHandle handle, Point *indent) CARBON_SYMBOL(SetListCellIndent);
void carbon_SetListCellIndent(ListHandle handle, Point *indent) { LIST_OR(); if (indent) found->record.indent = *indent; }

void carbon_SetListClickLoop(ListHandle handle, void *loop) CARBON_SYMBOL(SetListClickLoop);
void carbon_SetListClickLoop(ListHandle handle, void *loop) { LIST_OR(); found->record.lClickLoop = loop; }

void carbon_SetListClickTime(ListHandle handle, int32_t time) CARBON_SYMBOL(SetListClickTime);
void carbon_SetListClickTime(ListHandle handle, int32_t time) { LIST_OR(); found->record.clikTime = time; }

void carbon_SetListFlags(ListHandle handle, uint32_t flags) CARBON_SYMBOL(SetListFlags);
void carbon_SetListFlags(ListHandle handle, uint32_t flags) { LIST_OR(); found->record.listFlags = (int8_t)flags; }

void carbon_SetListSelectionFlags(ListHandle handle, uint32_t flags) CARBON_SYMBOL(SetListSelectionFlags);
void carbon_SetListSelectionFlags(ListHandle handle, uint32_t flags) { LIST_OR(); found->record.selFlags = (int8_t)flags; }

void carbon_SetListLastClick(ListHandle handle, Cell *cell) CARBON_SYMBOL(SetListLastClick);
void carbon_SetListLastClick(ListHandle handle, Cell *cell) { LIST_OR(); if (cell) found->record.lastClick = *cell; }

void carbon_SetListPort(ListHandle handle, CGrafPtr port) CARBON_SYMBOL(SetListPort);
void carbon_SetListPort(ListHandle handle, CGrafPtr port) { LIST_OR(); found->record.port = port; }

void carbon_SetListRefCon(ListHandle handle, int32_t refCon) CARBON_SYMBOL(SetListRefCon);
void carbon_SetListRefCon(ListHandle handle, int32_t refCon) { LIST_OR(); found->record.refCon = refCon; }

void carbon_SetListUserHandle(ListHandle handle, Handle user) CARBON_SYMBOL(SetListUserHandle);
void carbon_SetListUserHandle(ListHandle handle, Handle user) { LIST_OR(); found->record.userHandle = user; }

void carbon_SetListViewBounds(ListHandle handle, const Rect *view) CARBON_SYMBOL(SetListViewBounds);
void carbon_SetListViewBounds(ListHandle handle, const Rect *view) {
    LIST_OR();
    if (!view) return;
    found->record.rView = *view;
    place_scroll_bars(found);
    set_visible(found, found->record.visible.top, found->record.visible.left);
}

// MARK: - Procedure pointers

void *carbon_NewListClickLoopUPP(void *proc) CARBON_SYMBOL(NewListClickLoopUPP);
void *carbon_NewListClickLoopUPP(void *proc) { return proc; }
void carbon_DisposeListClickLoopUPP(void *upp) CARBON_SYMBOL(DisposeListClickLoopUPP);
void carbon_DisposeListClickLoopUPP(void *upp) { (void)upp; }
void *carbon_NewListSearchUPP(void *proc) CARBON_SYMBOL(NewListSearchUPP);
void *carbon_NewListSearchUPP(void *proc) { return proc; }
void carbon_DisposeListSearchUPP(void *upp) CARBON_SYMBOL(DisposeListSearchUPP);
void carbon_DisposeListSearchUPP(void *upp) { (void)upp; }

Boolean carbon_InvokeListClickLoopUPP(void *upp) CARBON_SYMBOL(InvokeListClickLoopUPP);
Boolean carbon_InvokeListClickLoopUPP(void *upp) { return upp ? ((Boolean (*)(void))upp)() : 1; }

void carbon_InvokeListDefUPP(int16_t message, Boolean selected, Rect *rect, Cell cell, int16_t offset, int16_t length, ListHandle handle, void *upp)
    CARBON_SYMBOL(InvokeListDefUPP);
void carbon_InvokeListDefUPP(int16_t message, Boolean selected, Rect *rect, Cell cell, int16_t offset, int16_t length, ListHandle handle, void *upp) {
    if (upp) ((ListDefProc)upp)(message, selected, rect, cell, offset, length, handle);
}

int16_t carbon_InvokeListSearchUPP(void *a, void *b, int16_t aLength, int16_t bLength, void *upp) CARBON_SYMBOL(InvokeListSearchUPP);
int16_t carbon_InvokeListSearchUPP(void *a, void *b, int16_t aLength, int16_t bLength, void *upp) {
    return upp ? ((int16_t (*)(void *, void *, int16_t, int16_t))upp)(a, b, aLength, bLength) : 1;
}
