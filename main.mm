// ============================================================
//  Notepad — minimal document editor for macOS
//  Supports: .txt, .md, .docx (read/write), .doc (read-only)
//  Dark/light theme with centered column
// ============================================================

#import <Cocoa/Cocoa.h>
#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// Build fingerprint: the Makefile passes the SHA-256 of this file, and the
// build and release checks look for it in the binary to prove the app was
// compiled from the current source (not a stale build with a new Info.plist).
#ifndef NOTEPAD_SOURCE_SHA256
#define NOTEPAD_SOURCE_SHA256 "unknown"
#endif
__attribute__((used)) static const char kSourceStamp[] =
    "NOTEPAD-SOURCE-SHA256:" NOTEPAD_SOURCE_SHA256;

// ============================================================
// MARK: - NSUserDefaults Keys
// ============================================================

static NSString *const kFontFamilyKey      = @"FontFamily";
static NSString *const kFontSizeKey        = @"FontSize";
static NSString *const kLineSpacingKey     = @"LineSpacing";
static NSString *const kTypewriterModeKey  = @"TypewriterMode";
static NSString *const kSpellCheckKey      = @"SpellChecking";

// ============================================================
// MARK: - Line Number Ruler View
// ============================================================

@interface LineNumberRulerView : NSRulerView
@property (nonatomic, weak) NSTextView *clientTextView;
@end

@implementation LineNumberRulerView

static const CGFloat kRulerWidth = 50.0;

- (instancetype)initWithScrollView:(NSScrollView *)sv clientTextView:(NSTextView *)tv {
    self = [super initWithScrollView:sv orientation:NSVerticalRuler];
    if (self) {
        _clientTextView = tv;
        self.clientView  = tv;
        self.ruleThickness = kRulerWidth;
        [[NSNotificationCenter defaultCenter]
            addObserver:self
               selector:@selector(textDidChange:)
                   name:NSTextStorageDidProcessEditingNotification
                 object:tv.textStorage];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)textDidChange:(NSNotification *)note {
    [self setNeedsDisplay:YES];
}

- (void)drawHashMarksAndLabelsInRect:(NSRect)rect {
    NSTextView *tv = self.clientTextView;
    if (!tv) return;

    NSLayoutManager *lm  = tv.layoutManager;
    (void)tv.textContainer;
    NSString        *str = tv.string;
    NSUInteger       len = str.length;

    [[NSColor controlBackgroundColor] setFill];
    NSRectFill(self.bounds);

    [[NSColor separatorColor] setStroke];
    [NSBezierPath strokeLineFromPoint:NSMakePoint(kRulerWidth - 0.5, 0)
                              toPoint:NSMakePoint(kRulerWidth - 0.5, self.bounds.size.height)];

    NSDictionary *attrs = @{
        NSFontAttributeName            : [NSFont monospacedDigitSystemFontOfSize:11.0
                                                                           weight:NSFontWeightRegular],
        NSForegroundColorAttributeName : [NSColor secondaryLabelColor]
    };

    NSPoint containerOrigin = tv.textContainerOrigin;
    NSUInteger glyphIdx     = 0;
    NSUInteger lineNumber   = 1;

    while (glyphIdx < lm.numberOfGlyphs) {
        NSRange lineGlyphRange;
        NSRect  lineRect = [lm lineFragmentRectForGlyphAtIndex:glyphIdx
                                                 effectiveRange:&lineGlyphRange];

        CGFloat yInRuler = lineRect.origin.y + containerOrigin.y
                         - self.scrollView.documentVisibleRect.origin.y;

        if (yInRuler + lineRect.size.height >= rect.origin.y &&
            yInRuler <= rect.origin.y + rect.size.height) {

            NSString *label   = [NSString stringWithFormat:@"%lu", (unsigned long)lineNumber];
            NSSize    labSize = [label sizeWithAttributes:attrs];
            NSRect    labRect = NSMakeRect(kRulerWidth - labSize.width - 6.0,
                                          yInRuler + (lineRect.size.height - labSize.height) / 2.0,
                                          labSize.width, labSize.height);
            [label drawInRect:labRect withAttributes:attrs];
        }

        NSRange charRange = [lm characterRangeForGlyphRange:lineGlyphRange
                                           actualGlyphRange:nil];
        NSUInteger nextCharIdx = NSMaxRange(charRange);

        if (nextCharIdx < len) {
            unichar ch = [str characterAtIndex:nextCharIdx - 1];
            if (ch == '\n') lineNumber++;
        }

        glyphIdx = NSMaxRange(lineGlyphRange);

        if (glyphIdx < lm.numberOfGlyphs) {
            NSRange nextCharRange = [lm characterRangeForGlyphRange:
                                        NSMakeRange(glyphIdx, 1)
                                               actualGlyphRange:nil];
            NSUInteger prevEnd   = NSMaxRange(charRange);
            NSUInteger nextStart = nextCharRange.location;
            for (NSUInteger i = prevEnd; i < nextStart && i < len; i++) {
                if ([str characterAtIndex:i] == '\n') lineNumber++;
            }
        }
    }

    if (len == 0) {
        NSString *label   = @"1";
        NSSize    labSize = [label sizeWithAttributes:attrs];
        NSRect    labRect = NSMakeRect(kRulerWidth - labSize.width - 6.0,
                                      containerOrigin.y - self.scrollView.documentVisibleRect.origin.y
                                          + (tv.font.ascender + tv.font.descender) / 2.0,
                                      labSize.width, labSize.height);
        [label drawInRect:labRect withAttributes:attrs];
    }
}

@end

// ============================================================
// MARK: - Find & Replace Panel Controller
// ============================================================

@interface FindReplaceController : NSObject <NSTextFieldDelegate>
@property (nonatomic, strong) NSPanel       *panel;
@property (nonatomic, strong) NSTextField   *findField;
@property (nonatomic, strong) NSTextField   *replaceField;
@property (nonatomic, weak)   NSTextView    *targetTextView;
@property (nonatomic, assign) NSUInteger     lastFoundLocation;
- (instancetype)initWithTargetTextView:(NSTextView *)tv;
- (void)showPanel;
- (IBAction)findNext:(id)sender;
- (IBAction)findPrevious:(id)sender;
- (void)setFindString:(NSString *)string;
@end

@implementation FindReplaceController

- (instancetype)initWithTargetTextView:(NSTextView *)tv {
    self = [super init];
    if (self) {
        _targetTextView  = tv;
        _lastFoundLocation = 0;
        [self buildPanel];
    }
    return self;
}

- (void)buildPanel {
    NSRect panelFrame = NSMakeRect(0, 0, 420, 140);
    _panel = [[NSPanel alloc] initWithContentRect:panelFrame
                                        styleMask:NSWindowStyleMaskTitled
                                                 | NSWindowStyleMaskClosable
                                                 | NSWindowStyleMaskUtilityWindow
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
    _panel.title       = @"Find & Replace";
    _panel.floatingPanel = YES;
    _panel.becomesKeyOnlyIfNeeded = YES;

    NSView *content = _panel.contentView;

    NSTextField *findLabel    = [self labelWithString:@"Find:"    frame:NSMakeRect(12, 96, 70, 20)];
    NSTextField *replaceLabel = [self labelWithString:@"Replace:" frame:NSMakeRect(12, 64, 70, 20)];
    [content addSubview:findLabel];
    [content addSubview:replaceLabel];

    _findField = [[NSTextField alloc] initWithFrame:NSMakeRect(88, 93, 316, 24)];
    _findField.delegate = self;
    [content addSubview:_findField];

    _replaceField = [[NSTextField alloc] initWithFrame:NSMakeRect(88, 61, 316, 24)];
    [content addSubview:_replaceField];

    NSButton *btnFind    = [self buttonWithTitle:@"Find Next"   action:@selector(findNext:)   frame:NSMakeRect(12,  16, 100, 32)];
    NSButton *btnReplace = [self buttonWithTitle:@"Replace"     action:@selector(replaceOne:)  frame:NSMakeRect(120, 16, 100, 32)];
    NSButton *btnAll     = [self buttonWithTitle:@"Replace All" action:@selector(replaceAll:)  frame:NSMakeRect(228, 16, 108, 32)];
    NSButton *btnClose   = [self buttonWithTitle:@"Close"       action:@selector(closePanel:)  frame:NSMakeRect(344, 16,  64, 32)];

    for (NSButton *b in @[btnFind, btnReplace, btnAll, btnClose])
        [content addSubview:b];

    btnFind.keyEquivalent = @"\r";
}

- (NSTextField *)labelWithString:(NSString *)s frame:(NSRect)r {
    NSTextField *tf = [[NSTextField alloc] initWithFrame:r];
    tf.stringValue   = s;
    tf.editable      = NO;
    tf.bordered      = NO;
    tf.backgroundColor = [NSColor clearColor];
    tf.alignment     = NSTextAlignmentRight;
    return tf;
}

- (NSButton *)buttonWithTitle:(NSString *)title action:(SEL)action frame:(NSRect)frame {
    NSButton *btn = [[NSButton alloc] initWithFrame:frame];
    btn.title  = title;
    btn.target = self;
    btn.action = action;
    btn.bezelStyle = NSBezelStyleRounded;
    return btn;
}

- (void)showPanel {
    [_panel center];
    [_panel makeKeyAndOrderFront:nil];
    [_findField becomeFirstResponder];
}

- (void)controlTextDidChange:(NSNotification *)note {
    _lastFoundLocation = 0;
}

- (IBAction)findNext:(id)sender {
    NSString *needle = _findField.stringValue;
    if (needle.length == 0) return;

    NSString *haystack = _targetTextView.string;
    NSUInteger searchFrom = _lastFoundLocation;

    NSRange sel = _targetTextView.selectedRange;
    if (sel.length > 0 && sel.location == _lastFoundLocation)
        searchFrom = NSMaxRange(sel);

    NSRange found = [haystack rangeOfString:needle
                                    options:NSCaseInsensitiveSearch
                                      range:NSMakeRange(searchFrom, haystack.length - searchFrom)];

    if (found.location == NSNotFound && searchFrom > 0) {
        found = [haystack rangeOfString:needle
                                options:NSCaseInsensitiveSearch
                                  range:NSMakeRange(0, haystack.length)];
    }

    if (found.location != NSNotFound) {
        _lastFoundLocation = found.location;
        [_targetTextView setSelectedRange:found];
        [_targetTextView scrollRangeToVisible:found];
    } else {
        NSBeep();
    }
}

- (IBAction)replaceOne:(id)sender {
    NSRange sel = _targetTextView.selectedRange;
    NSString *needle = _findField.stringValue;
    if (needle.length == 0 || sel.length == 0) { [self findNext:sender]; return; }

    NSString *selected = [_targetTextView.string substringWithRange:sel];
    if ([selected caseInsensitiveCompare:needle] == NSOrderedSame) {
        NSString *replacement = _replaceField.stringValue;
        if ([_targetTextView shouldChangeTextInRange:sel replacementString:replacement]) {
            [_targetTextView.textStorage replaceCharactersInRange:sel withString:replacement];
            [_targetTextView didChangeText];
            _lastFoundLocation = sel.location + replacement.length;
        }
    }
    [self findNext:sender];
}

- (IBAction)replaceAll:(id)sender {
    NSString *needle      = _findField.stringValue;
    NSString *replacement = _replaceField.stringValue;
    if (needle.length == 0) return;

    NSString *original = _targetTextView.string;
    NSString *result   = [original stringByReplacingOccurrencesOfString:needle
                                                             withString:replacement
                                                                options:NSCaseInsensitiveSearch
                                                                  range:NSMakeRange(0, original.length)];
    if (![result isEqualToString:original]) {
        NSRange full = NSMakeRange(0, original.length);
        if ([_targetTextView shouldChangeTextInRange:full replacementString:result]) {
            [_targetTextView.textStorage replaceCharactersInRange:full withString:result];
            [_targetTextView didChangeText];
        }
    }
    _lastFoundLocation = 0;
}

- (IBAction)findPrevious:(id)sender {
    NSString *needle = _findField.stringValue;
    if (needle.length == 0) return;

    NSString *haystack = _targetTextView.string;
    NSRange sel = _targetTextView.selectedRange;
    NSUInteger searchEnd = (sel.location != NSNotFound) ? sel.location : _lastFoundLocation;

    NSRange found = NSMakeRange(NSNotFound, 0);
    if (searchEnd > 0)
        found = [haystack rangeOfString:needle
                                options:NSCaseInsensitiveSearch | NSBackwardsSearch
                                  range:NSMakeRange(0, searchEnd)];
    if (found.location == NSNotFound)
        found = [haystack rangeOfString:needle
                                options:NSCaseInsensitiveSearch | NSBackwardsSearch
                                  range:NSMakeRange(0, haystack.length)];

    if (found.location != NSNotFound) {
        _lastFoundLocation = found.location;
        [_targetTextView setSelectedRange:found];
        [_targetTextView scrollRangeToVisible:found];
    } else {
        NSBeep();
    }
}

- (void)setFindString:(NSString *)string {
    _findField.stringValue = string;
    _lastFoundLocation = 0;
}

- (IBAction)closePanel:(id)sender {
    [_panel orderOut:nil];
}

@end

// ============================================================
// MARK: - Weak Script Message Handler Proxy
// ============================================================

@interface WeakScriptMessageHandler : NSObject <WKScriptMessageHandler>
- (instancetype)initWithDelegate:(id<WKScriptMessageHandler>)delegate;
@end

@implementation WeakScriptMessageHandler {
    __weak id<WKScriptMessageHandler> _delegate;
}
- (instancetype)initWithDelegate:(id<WKScriptMessageHandler>)delegate {
    self = [super init];
    if (self) _delegate = delegate;
    return self;
}
- (void)userContentController:(WKUserContentController *)ucc
      didReceiveScriptMessage:(WKScriptMessage *)message {
    [_delegate userContentController:ucc didReceiveScriptMessage:message];
}
@end

// ============================================================
// MARK: - Custom Text View (image-paste intercept)
// ============================================================

@protocol NPTextViewDelegate <NSTextViewDelegate>
- (BOOL)textViewHandleImagePaste:(NSTextView *)textView;
@end

@interface NPTextView : NSTextView
@end

@implementation NPTextView

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item {
    if (item.action == @selector(paste:)) {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        if ([pb canReadItemWithDataConformingToTypes:@[NSPasteboardTypePNG,
                                                       NSPasteboardTypeTIFF]]) {
            return YES;
        }
    }
    return [super validateUserInterfaceItem:item];
}

- (void)paste:(id)sender {
    id<NPTextViewDelegate> d = (id<NPTextViewDelegate>)self.delegate;
    if ([d respondsToSelector:@selector(textViewHandleImagePaste:)] &&
        [d textViewHandleImagePaste:self]) {
        return;
    }
    [super paste:sender];
}

@end

// ============================================================
// MARK: - Drop Target View
// ============================================================

@protocol DropTargetDelegate <NSObject>
- (void)dropTargetDidReceiveFile:(NSString *)path;
@end

@interface DropTargetView : NSView
@property (nonatomic, weak) id<DropTargetDelegate> dropDelegate;
@end

@implementation DropTargetView
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    return self;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    if ([sender.draggingPasteboard canReadObjectForClasses:@[[NSURL class]]
         options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}])
        return NSDragOperationCopy;
    return NSDragOperationNone;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    NSArray *urls = [sender.draggingPasteboard readObjectsForClasses:@[[NSURL class]]
        options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    if (urls.firstObject) {
        [_dropDelegate dropTargetDidReceiveFile:[(NSURL *)urls.firstObject path]];
        return YES;
    }
    return NO;
}
@end

// ============================================================
// MARK: - Offscreen PDF Renderer
// ============================================================
// Renders a standalone HTML string to a paginated PDF using an offscreen
// WKWebView. The web view must finish loading before the PDF is produced, so
// the renderer keeps itself alive (via a static set) until the print operation
// completes, then releases itself.
@interface ExportPDFRenderer : NSObject <WKNavigationDelegate>
- (void)renderHTML:(NSString *)html
           baseURL:(NSURL *)baseURL
             toPDF:(NSString *)destPath
           onError:(void (^)(NSString *message))onError;
@end

// ============================================================
// MARK: - Application Delegate / Main Editor Window
// ============================================================

@class EditorWindowController;

// The application delegate owns the global menu and the set of open document
// windows. Each document lives in its own EditorWindowController; menu commands
// route to the focused window through the responder chain.
@interface AppDelegate : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property (nonatomic, strong) NSMutableArray<EditorWindowController *> *editors;
- (EditorWindowController *)openEditorWithPath:(NSString *)path;
@end

// One document window: the editor, preview, find panel, file state, and all the
// per-document commands. An NSWindowController so it sits in the responder chain
// after its window and receives the routed menu actions.
@interface EditorWindowController : NSWindowController <NPTextViewDelegate, NSWindowDelegate, WKScriptMessageHandler, WKNavigationDelegate, NSToolbarDelegate, NSMenuDelegate, DropTargetDelegate>
@property (nonatomic, strong) NSTextView            *textView;
@property (nonatomic, strong) NSScrollView          *scrollView;
@property (nonatomic, strong) LineNumberRulerView   *rulerView;
@property (nonatomic, strong) FindReplaceController *findReplace;
@property (nonatomic, copy)   NSString              *currentFilePath;
@property (nonatomic, assign) BOOL                   isDirty;
// Font state
@property (nonatomic, assign) CGFloat                currentFontSize;
@property (nonatomic, copy)   NSString              *fontFamily;
@property (nonatomic, assign) CGFloat                currentLineSpacing;
@property (nonatomic, strong) NSTextField           *statusBar;
// Preview
@property (nonatomic, strong) WKWebView             *previewWebView;
@property (nonatomic, strong) NSTimer               *previewTimer;
@property (nonatomic, strong) NSTimer               *formatTimer;
@property (nonatomic, assign) BOOL                   editMode;          // YES=editor, NO=preview
@property (nonatomic, assign) CGFloat                previewFontSize;
@property (nonatomic, assign) BOOL                   previewResetScroll; // next preview load starts at top
// Format
@property (nonatomic, copy)   NSString              *fileFormat;        // txt, md, docx, doc
// Custom text color (nil = use theme default)
@property (nonatomic, strong) NSColor               *customTextColor;
// Syntax highlighting guard
@property (nonatomic, assign) BOOL                   isHighlighting;
// New features
@property (nonatomic, assign) BOOL                   typewriterMode;
@property (nonatomic, assign) BOOL                   focusMode;
@property (nonatomic, strong) NSPopUpButton         *headingStylePopup;
@property (nonatomic, strong) NSPanel               *prefsPanel;
@property (nonatomic, assign) CGFloat                columnWidth;
@property (nonatomic, assign) BOOL                   suppressSelectionFormat;
- (instancetype)initWithFilePath:(NSString *)path;
- (void)buildMenu;
- (void)teardown;
- (BOOL)loadFileAtPath:(NSString *)path;
- (BOOL)doSave;
- (NSAlert *)unsavedChangesAlertWithAction:(NSString *)action;
@end

static NSString *gPendingOpenPath = nil;
static NSString *const kPreviewFontSizeKey     = @"PreviewFontSize";
static const CGFloat   kPreviewFontSizeDefault = 15.0;
static const CGFloat   kPreviewFontSizeMin     = 8.0;
static const CGFloat   kPreviewFontSizeMax     = 72.0;
static const CGFloat   kVInset                 = 24.0;
static const CGFloat   kHInsetMax              = 48.0;
static NSString *const kColumnWidthKey         = @"ColumnWidth";
static const CGFloat   kColumnWidthDefault     = 720.0;
static const CGFloat   kColumnWidthMin         = 300.0;
static const CGFloat   kColumnWidthMax         = 1200.0;
static NSString *const kCustomTextColorKey     = @"CustomTextColor";
static NSString *const kWordGoalKey            = @"WordGoal";   // 0 = no goal
static NSString *const kFocusModeKey           = @"FocusMode";

@implementation EditorWindowController

// ── Lifecycle ─────────────────────────────────────────────

- (instancetype)initWithFilePath:(NSString *)path {
    self = [super initWithWindow:nil];
    if (!self) return nil;
    [self initDocumentState];
    [self buildWindow];                 // creates and assigns self.window
    _textView.continuousSpellCheckingEnabled =
        [[NSUserDefaults standardUserDefaults] boolForKey:kSpellCheckKey];
    // Each window tracks system appearance changes for its own views.
    [NSApp addObserver:self forKeyPath:@"effectiveAppearance" options:0 context:nil];
    if (path) [self loadFileAtPath:path];
    return self;
}

// Removes this window's observers so it can be released after it closes.
- (void)teardown {
    @try { [NSApp removeObserver:self forKeyPath:@"effectiveAppearance"]; }
    @catch (__unused NSException *e) {}
}

- (void)initDocumentState {
    _currentFontSize    = 18.0;
    _fontFamily         = @"mono";
    _currentLineSpacing = 0.0;
    _editMode           = YES;
    _fileFormat         = @"txt";
    NSData *colorData = [[NSUserDefaults standardUserDefaults] dataForKey:kCustomTextColorKey];
    if (colorData) {
        _customTextColor = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSColor class]
                                                             fromData:colorData error:nil];
    }
    double savedPreviewSize = [[NSUserDefaults standardUserDefaults] doubleForKey:kPreviewFontSizeKey];
    _previewFontSize    = (savedPreviewSize >= kPreviewFontSizeMin && savedPreviewSize <= kPreviewFontSizeMax)
                              ? savedPreviewSize : kPreviewFontSizeDefault;

    // Load persisted preferences
    NSString *savedFamily = [[NSUserDefaults standardUserDefaults] stringForKey:kFontFamilyKey];
    if (savedFamily) _fontFamily = savedFamily;
    double savedSize = [[NSUserDefaults standardUserDefaults] doubleForKey:kFontSizeKey];
    if (savedSize >= 8 && savedSize <= 72) _currentFontSize = savedSize;
    double savedSpacing = [[NSUserDefaults standardUserDefaults] doubleForKey:kLineSpacingKey];
    if (savedSpacing >= 0) _currentLineSpacing = savedSpacing;
    _typewriterMode = [[NSUserDefaults standardUserDefaults] boolForKey:kTypewriterModeKey];
    _focusMode      = [[NSUserDefaults standardUserDefaults] boolForKey:kFocusModeKey];
    double savedColWidth = [[NSUserDefaults standardUserDefaults] doubleForKey:kColumnWidthKey];
    _columnWidth = (savedColWidth >= kColumnWidthMin && savedColWidth <= kColumnWidthMax)
                       ? savedColWidth : kColumnWidthDefault;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"effectiveAppearance"]) {
        [self applyTheme];
        [self applyWYSIWYMFormatting];
        if (!_editMode) [self updatePreview];
    }
}

// ── Window & Views ────────────────────────────────────────

- (void)buildWindow {
    NSRect frame = NSMakeRect(0, 0, 820, 700);
    self.window = [[NSWindow alloc] initWithContentRect:frame
                                          styleMask:NSWindowStyleMaskTitled
                                                   | NSWindowStyleMaskResizable
                                                   | NSWindowStyleMaskClosable
                                                   | NSWindowStyleMaskMiniaturizable
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    self.window.title    = @"Untitled — Notepad";
    self.window.delegate = self;
    [self.window center];

    // Full-screen support. (No shared frame autosave — multiple windows would
    // collide on one key; the app delegate cascades new windows instead.)
    self.window.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;

    // Set up drop target as content view
    DropTargetView *dropView = [[DropTargetView alloc] initWithFrame:self.window.contentView.frame];
    dropView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    dropView.dropDelegate = self;
    self.window.contentView = dropView;

    static const CGFloat kStatusBarHeight = 22.0;
    NSRect cb = self.window.contentView.bounds;
    CGFloat editH = cb.size.height - kStatusBarHeight;
    NSRect editFrame = NSMakeRect(0, kStatusBarHeight, cb.size.width, editH);

    // ── Editor scroll view ─────────────────────────────────
    _scrollView = [[NSScrollView alloc] initWithFrame:editFrame];
    _scrollView.autoresizingMask      = NSViewWidthSizable | NSViewHeightSizable;
    _scrollView.hasVerticalScroller   = YES;
    _scrollView.hasHorizontalScroller = NO;
    _scrollView.autohidesScrollers    = YES;

    NSSize contentSize = _scrollView.contentSize;
    NSTextContainer *tc = [[NSTextContainer alloc] initWithSize:
                             NSMakeSize(contentSize.width, CGFLOAT_MAX)];
    tc.widthTracksTextView = YES;

    NSLayoutManager *lm = [[NSLayoutManager alloc] init];
    NSTextStorage   *ts = [[NSTextStorage alloc] init];
    [ts addLayoutManager:lm];
    [lm addTextContainer:tc];

    _textView = [[NPTextView alloc] initWithFrame:
                    NSMakeRect(0, 0, contentSize.width, contentSize.height)
                                    textContainer:tc];
    _textView.autoresizingMask             = NSViewWidthSizable;
    _textView.minSize                      = NSMakeSize(0, contentSize.height);
    _textView.maxSize                      = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
    _textView.verticallyResizable          = YES;
    _textView.horizontallyResizable        = NO;
    _textView.font                         = [NSFont monospacedSystemFontOfSize:_currentFontSize
                                                                         weight:NSFontWeightRegular];
    _textView.automaticSpellingCorrectionEnabled = NO;
    _textView.automaticQuoteSubstitutionEnabled  = NO;
    _textView.automaticDashSubstitutionEnabled   = NO;
    _textView.richText                     = NO;
    _textView.allowsUndo                   = YES;
    _textView.delegate                     = self;

    _scrollView.documentView = _textView;

    _rulerView = [[LineNumberRulerView alloc] initWithScrollView:_scrollView
                                                  clientTextView:_textView];
    _scrollView.verticalRulerView  = _rulerView;
    _scrollView.rulersVisible      = NO;   // off by default

    // ── Preview web view (same frame, hidden while editing) ──
    WKWebViewConfiguration *wkConfig = [[WKWebViewConfiguration alloc] init];
    WKUserContentController *ucc = [[WKUserContentController alloc] init];
    [ucc addScriptMessageHandler:[[WeakScriptMessageHandler alloc] initWithDelegate:self]
                             name:@"copyCode"];
    [ucc addScriptMessageHandler:[[WeakScriptMessageHandler alloc] initWithDelegate:self]
                             name:@"toggleTask"];
    wkConfig.userContentController = ucc;
    _previewWebView = [[WKWebView alloc] initWithFrame:editFrame configuration:wkConfig];
    _previewWebView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _previewWebView.navigationDelegate = self;
    _previewWebView.hidden           = YES;

    [self.window.contentView addSubview:_scrollView];
    [self.window.contentView addSubview:_previewWebView];

    // ── Status bar ─────────────────────────────────────────
    _statusBar = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, cb.size.width, kStatusBarHeight)];
    _statusBar.editable         = NO;
    _statusBar.bordered         = NO;
    _statusBar.drawsBackground  = YES;
    _statusBar.backgroundColor  = [NSColor controlBackgroundColor];
    _statusBar.font             = [NSFont monospacedDigitSystemFontOfSize:11.0
                                                                   weight:NSFontWeightRegular];
    _statusBar.textColor        = [NSColor secondaryLabelColor];
    _statusBar.alignment        = NSTextAlignmentCenter;
    _statusBar.autoresizingMask = NSViewWidthSizable;
    [self.window.contentView addSubview:_statusBar];

    NSBox *separator = [[NSBox alloc] initWithFrame:NSMakeRect(0, kStatusBarHeight - 1,
                                                                cb.size.width, 1)];
    separator.boxType          = NSBoxSeparator;
    separator.autoresizingMask = NSViewWidthSizable;
    [self.window.contentView addSubview:separator];

    [self applyTheme];
    [self applyFont];
    [self updateTextContainerInset];

    _findReplace = [[FindReplaceController alloc] initWithTargetTextView:_textView];
    [self updateStatusBar];

    // Set up NSToolbar
    [self setupToolbar];
}

// ── Toolbar ───────────────────────────────────────────────

- (void)setupToolbar {
    NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"MainToolbar"];
    tb.delegate = self;
    tb.allowsUserCustomization = NO;
    tb.displayMode = NSToolbarDisplayModeIconOnly;
    self.window.toolbar = tb;
}

// NSToolbarDelegate

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return @[@"Bold", @"Italic", @"Underline", @"Strikethrough",
             NSToolbarSpaceItemIdentifier,
             @"AlignLeft", @"AlignCenter", @"AlignRight",
             NSToolbarFlexibleSpaceItemIdentifier,
             @"HeadingStyle"];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarAllowedItemIdentifiers:toolbar];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
     itemForItemIdentifier:(NSToolbarItemIdentifier)ident
 willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:ident];
    if ([ident isEqualToString:@"Bold"]) {
        item.image = [NSImage imageWithSystemSymbolName:@"bold" accessibilityDescription:@"Bold"];
        item.label = @"Bold"; item.action = @selector(toggleBoldface:); item.target = nil;
        item.toolTip = @"Bold (⌘B)";
    } else if ([ident isEqualToString:@"Italic"]) {
        item.image = [NSImage imageWithSystemSymbolName:@"italic" accessibilityDescription:@"Italic"];
        item.label = @"Italic"; item.action = @selector(toggleItalic:); item.target = nil;
    } else if ([ident isEqualToString:@"Underline"]) {
        item.image = [NSImage imageWithSystemSymbolName:@"underline" accessibilityDescription:@"Underline"];
        item.label = @"Underline"; item.action = @selector(toggleUnderline:); item.target = nil;
    } else if ([ident isEqualToString:@"Strikethrough"]) {
        item.image = [NSImage imageWithSystemSymbolName:@"strikethrough" accessibilityDescription:@"Strikethrough"];
        item.label = @"Strike"; item.action = @selector(toggleStrikethrough:); item.target = nil;
    } else if ([ident isEqualToString:@"AlignLeft"]) {
        item.image = [NSImage imageWithSystemSymbolName:@"text.alignleft" accessibilityDescription:@"Left"];
        item.label = @"Left"; item.action = @selector(alignLeft:); item.target = nil;
    } else if ([ident isEqualToString:@"AlignCenter"]) {
        item.image = [NSImage imageWithSystemSymbolName:@"text.aligncenter" accessibilityDescription:@"Center"];
        item.label = @"Center"; item.action = @selector(alignCenter:); item.target = nil;
    } else if ([ident isEqualToString:@"AlignRight"]) {
        item.image = [NSImage imageWithSystemSymbolName:@"text.alignright" accessibilityDescription:@"Right"];
        item.label = @"Right"; item.action = @selector(alignRight:); item.target = nil;
    } else if ([ident isEqualToString:@"HeadingStyle"]) {
        _headingStylePopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,130,24) pullsDown:NO];
        NSArray *titles = @[@"Normal", @"Heading 1", @"Heading 2", @"Heading 3", @"Heading 4", @"Heading 5", @"Heading 6"];
        for (NSUInteger i = 0; i < titles.count; i++) {
            [_headingStylePopup addItemWithTitle:titles[i]];
            [_headingStylePopup itemAtIndex:i].tag = (NSInteger)i;
        }
        _headingStylePopup.target = self;
        _headingStylePopup.action = @selector(headingPopupChanged:);
        // Fixed width via Auto Layout; NSToolbarItem minSize/maxSize are
        // deprecated since macOS 12. Height comes from the popup itself.
        _headingStylePopup.translatesAutoresizingMaskIntoConstraints = NO;
        [_headingStylePopup.widthAnchor constraintEqualToConstant:130].active = YES;
        item.view = _headingStylePopup;
        item.label = @"Style";
    }
    return item;
}

- (BOOL)validateToolbarItem:(NSToolbarItem *)item {
    if ([item.itemIdentifier isEqualToString:@"HeadingStyle"])
        return [self isRichTextMode] && _editMode;
    return [self isRichTextMode] && _editMode;
}

- (IBAction)headingPopupChanged:(id)sender {
    NSInteger level = [_headingStylePopup selectedItem].tag;
    NSRange sel = _textView.selectedRange;
    NSRange paraRange = [_textView.string paragraphRangeForRange:sel];
    static CGFloat sizes[] = {0, 28, 22, 18, 14, 13, 12};
    NSFont *font = (level == 0) ? [self currentFont] : [NSFont boldSystemFontOfSize:sizes[level]];
    [_textView.textStorage addAttribute:NSFontAttributeName value:font range:paraRange];
    _isDirty = YES;
    [self updateTitle];
}

// ── Bold / Italic / Underline / Strikethrough ─────────────
// Targets of the toolbar buttons and Format menu (nil-targeted, so they reach
// the app delegate through the responder chain). AppKit has no handlers for
// these selectors, which left the buttons permanently disabled before 2.3.2.
// Word documents get real attributes; Markdown gets **, *, ~~ markers.

- (BOOL)canApplyInlineStyle:(SEL)action {
    if (!_editMode) return NO;
    if ([self isRichTextMode]) return YES;
    if (![_fileFormat isEqualToString:@"md"]) return NO;
    return action != @selector(toggleUnderline:);   // Markdown has no underline
}

- (IBAction)toggleBoldface:(id)sender     { [self toggleInlineStyle:_cmd]; }
- (IBAction)toggleItalic:(id)sender       { [self toggleInlineStyle:_cmd]; }
- (IBAction)toggleUnderline:(id)sender    { [self toggleInlineStyle:_cmd]; }
- (IBAction)toggleStrikethrough:(id)sender { [self toggleInlineStyle:_cmd]; }

- (void)toggleInlineStyle:(SEL)action {
    if (![self canApplyInlineStyle:action]) { NSBeep(); return; }
    if ([self isRichTextMode]) {
        if (action == @selector(toggleBoldface:))      [self toggleRichTrait:NSBoldFontMask];
        else if (action == @selector(toggleItalic:))   [self toggleRichTrait:NSItalicFontMask];
        else if (action == @selector(toggleUnderline:))
            [self toggleRichLineStyle:NSUnderlineStyleAttributeName];
        else [self toggleRichLineStyle:NSStrikethroughStyleAttributeName];
    } else {
        if (action == @selector(toggleBoldface:))      [self toggleMarkdownMarker:@"**"];
        else if (action == @selector(toggleItalic:))   [self toggleMarkdownMarker:@"*"];
        else if (action == @selector(toggleStrikethrough:)) [self toggleMarkdownMarker:@"~~"];
    }
}

// Applies an attribute change to the selection as one undoable step, or to the
// typing attributes when nothing is selected.
- (void)changeSelectionAttributes:(void (^)(NSTextStorage *ts, NSRange range))change
                    typingChange:(NSDictionary *(^)(NSDictionary *attrs))typingChange {
    NSRange sel = _textView.selectedRange;
    if (sel.location == NSNotFound) return;
    if (sel.length == 0) {
        _textView.typingAttributes = typingChange(_textView.typingAttributes);
        return;
    }
    if (![_textView shouldChangeTextInRange:sel replacementString:nil]) return;
    NSTextStorage *ts = _textView.textStorage;
    [ts beginEditing];
    change(ts, sel);
    [ts endEditing];
    [_textView didChangeText];
}

- (void)toggleRichTrait:(NSFontTraitMask)trait {
    NSFontManager *fm = [NSFontManager sharedFontManager];
    NSRange sel = _textView.selectedRange;
    // Remove the trait only if the whole selection already has it.
    __block BOOL allHave = YES;
    if (sel.length) {
        [_textView.textStorage enumerateAttribute:NSFontAttributeName inRange:sel options:0
                                       usingBlock:^(id font, NSRange r, BOOL *stop) {
            (void)r;
            if (!font || !([fm traitsOfFont:font] & trait)) { allHave = NO; *stop = YES; }
        }];
    } else {
        NSFont *f = _textView.typingAttributes[NSFontAttributeName];
        allHave = f && ([fm traitsOfFont:f] & trait);
    }
    NSFont *(^convert)(NSFont *) = ^NSFont *(NSFont *f) {
        if (!f) f = [self currentFont];
        return allHave ? [fm convertFont:f toNotHaveTrait:trait] : [fm convertFont:f toHaveTrait:trait];
    };
    [self changeSelectionAttributes:^(NSTextStorage *ts, NSRange range) {
        [ts enumerateAttribute:NSFontAttributeName inRange:range options:0
                    usingBlock:^(id font, NSRange r, BOOL *stop) {
            (void)stop;
            [ts addAttribute:NSFontAttributeName value:convert(font) range:r];
        }];
    } typingChange:^NSDictionary *(NSDictionary *attrs) {
        NSMutableDictionary *m = [attrs mutableCopy];
        m[NSFontAttributeName] = convert(attrs[NSFontAttributeName]);
        return m;
    }];
}

- (void)toggleRichLineStyle:(NSAttributedStringKey)key {
    NSRange sel = _textView.selectedRange;
    __block BOOL allHave = YES;
    if (sel.length) {
        [_textView.textStorage enumerateAttribute:key inRange:sel options:0
                                       usingBlock:^(id v, NSRange r, BOOL *stop) {
            (void)r;
            if ([v integerValue] == NSUnderlineStyleNone) { allHave = NO; *stop = YES; }
        }];
    } else {
        allHave = [_textView.typingAttributes[key] integerValue] != NSUnderlineStyleNone;
    }
    [self changeSelectionAttributes:^(NSTextStorage *ts, NSRange range) {
        if (allHave) [ts removeAttribute:key range:range];
        else [ts addAttribute:key value:@(NSUnderlineStyleSingle) range:range];
    } typingChange:^NSDictionary *(NSDictionary *attrs) {
        NSMutableDictionary *m = [attrs mutableCopy];
        if (allHave) [m removeObjectForKey:key]; else m[key] = @(NSUnderlineStyleSingle);
        return m;
    }];
}

// Number of `c` characters running backwards from `loc` (exclusive) or
// forwards from `loc` (inclusive).
static NSUInteger NPRunBefore(NSString *s, NSUInteger loc, unichar c) {
    NSUInteger n = 0;
    while (loc > n && [s characterAtIndex:loc - n - 1] == c) n++;
    return n;
}
static NSUInteger NPRunAfter(NSString *s, NSUInteger loc, unichar c) {
    NSUInteger n = 0;
    while (loc + n < s.length && [s characterAtIndex:loc + n] == c) n++;
    return n;
}

// Does a run of `run` marker characters carry this marker? "*" is italic in
// runs of 1 or 3 (***x*** is bold italic); "**" is bold in runs of 2 or 3.
static BOOL NPRunHasMarker(NSUInteger run, NSString *marker) {
    if ([marker isEqualToString:@"*"])  return run == 1 || run == 3;
    if ([marker isEqualToString:@"**"]) return run == 2 || run == 3;
    return run == marker.length;                                   // "~~"
}

- (void)toggleMarkdownMarker:(NSString *)marker {
    NSString *str = _textView.string;
    NSRange sel = _textView.selectedRange;
    if (sel.location == NSNotFound) return;
    unichar c = [marker characterAtIndex:0];
    NSUInteger m = marker.length;

    // 1. Markers just outside the selection: **|text|** -> remove them
    //    (also **|** with an empty selection, undoing an empty pair).
    NSUInteger before = NPRunBefore(str, sel.location, c);
    NSUInteger after  = NPRunAfter(str, NSMaxRange(sel), c);
    if (NPRunHasMarker(before, marker) && NPRunHasMarker(after, marker)) {
        NSRange outer = NSMakeRange(sel.location - m, sel.length + 2 * m);
        NSString *inner = [str substringWithRange:sel];
        [_textView insertText:inner replacementRange:outer];
        _textView.selectedRange = NSMakeRange(outer.location, inner.length);
        return;
    }
    // 2. Markers inside the selection: |**text**| -> remove them.
    if (sel.length > 2 * m) {
        NSString *selText = [str substringWithRange:sel];
        NSUInteger lead  = NPRunAfter(selText, 0, c);
        NSUInteger trail = NPRunBefore(selText, selText.length, c);
        if (lead < selText.length && NPRunHasMarker(lead, marker) && NPRunHasMarker(trail, marker)) {
            NSString *inner = [selText substringWithRange:NSMakeRange(m, selText.length - 2 * m)];
            [_textView insertText:inner replacementRange:sel];
            _textView.selectedRange = NSMakeRange(sel.location, inner.length);
            return;
        }
    }
    // 3. Otherwise wrap; with no selection, leave the cursor between the markers.
    NSString *inner = [str substringWithRange:sel];
    [_textView insertText:[NSString stringWithFormat:@"%@%@%@", marker, inner, marker]
         replacementRange:sel];
    _textView.selectedRange = NSMakeRange(sel.location + m, inner.length);
}

// ── Theme ──────────────────────────────────────────────────

- (BOOL)isRichTextMode {
    return [_fileFormat isEqualToString:@"docx"] || [_fileFormat isEqualToString:@"doc"];
}

// HTML documents are edited as plain-text source but the preview renders the
// markup directly instead of running it through the Markdown renderer.
- (BOOL)isHTMLMode {
    return [_fileFormat isEqualToString:@"html"];
}

- (BOOL)isDarkMode {
    NSAppearanceName matched = [self.window.effectiveAppearance
        bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
    return [matched isEqualToString:NSAppearanceNameDarkAqua];
}

- (NSColor *)iaBgColor {
    return [self isDarkMode] ? [NSColor blackColor] : [NSColor whiteColor];
}

- (NSColor *)iaTextColor {
    BOOL dark = [self isDarkMode];
    NSColor *fallback = dark ? [NSColor whiteColor] : [NSColor blackColor];
    if (!_customTextColor) return fallback;
    // A custom colour is kept across light/dark, but only when it stays legible
    // against the current background (black in dark mode, white in light mode).
    // Otherwise a near-black custom colour would vanish on the dark background
    // (and a near-white one on the light background), so fall back to the
    // appearance default instead of showing invisible text.
    NSColor *c = [_customTextColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (!c) return fallback;
    CGFloat lum = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent;
    if (dark  && lum < 0.35) return fallback;
    if (!dark && lum > 0.65) return fallback;
    return _customTextColor;
}

- (NSColor *)iaHeadingColor {
    return [self isDarkMode]
        ? [NSColor colorWithRed:0x7F/255.0 green:0xBB/255.0 blue:0xE0/255.0 alpha:1.0]
        : [NSColor colorWithRed:0x24/255.0 green:0x58/255.0 blue:0xA5/255.0 alpha:1.0];
}

- (NSColor *)iaCodeColor {
    return [self iaTextColor];
}

- (void)applyTheme {
    NSColor *bg   = [self iaBgColor];
    NSColor *text = [self iaTextColor];
    _textView.backgroundColor     = bg;
    _textView.insertionPointColor = text;
    _scrollView.backgroundColor   = bg;
    self.window.backgroundColor       = bg;
    NSMutableParagraphStyle *para = [[NSMutableParagraphStyle alloc] init];
    para.lineSpacing = _currentLineSpacing;
    NSDictionary *typingAttrs = @{
        NSFontAttributeName            : [self currentFont],
        NSForegroundColorAttributeName : text,
        NSParagraphStyleAttributeName  : para,
    };
    _textView.typingAttributes = typingAttrs;
    // Only force text color in plain-text mode; rich text carries its own colours
    if (![self isRichTextMode]) {
        _textView.textColor = text;
    }
}

// ── Centered Column ────────────────────────────────────────

- (void)updateTextContainerInset {
    CGFloat availW = _scrollView.contentSize.width;
    CGFloat hInset = MIN(kHInsetMax, MAX(0.0, (availW - _columnWidth) / 2.0));
    _textView.textContainerInset = NSMakeSize(hInset, kVInset);
}

// ── Menu ──────────────────────────────────────────────────

- (void)buildMenu {
    NSMenu *main = [[NSMenu alloc] init];
    [NSApp setMainMenu:main];

    // App menu
    NSMenuItem *appItem = [main addItemWithTitle:@"" action:nil keyEquivalent:@""];
    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenu addItemWithTitle:@"About Notepad"
                       action:@selector(orderFrontStandardAboutPanel:)
                keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *prefsItem = [appMenu addItemWithTitle:@"Preferences…" action:@selector(showPreferences:) keyEquivalent:@","];
    prefsItem.target = nil;
    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *servicesItem = [appMenu addItemWithTitle:@"Services" action:nil keyEquivalent:@""];
    NSMenu *servicesMenu = [[NSMenu alloc] initWithTitle:@"Services"];
    servicesItem.submenu = servicesMenu;
    [NSApp setServicesMenu:servicesMenu];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Hide Notepad"  action:@selector(hide:)                  keyEquivalent:@"h"];
    NSMenuItem *hideOthers = [appMenu addItemWithTitle:@"Hide Others"
                                                action:@selector(hideOtherApplications:)
                                         keyEquivalent:@"h"];
    hideOthers.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    [appMenu addItemWithTitle:@"Show All"      action:@selector(unhideAllApplications:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Quit Notepad"  action:@selector(terminate:)             keyEquivalent:@"q"];
    appItem.submenu = appMenu;

    // File menu
    NSMenuItem *fileItem = [main addItemWithTitle:@"File" action:nil keyEquivalent:@""];
    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:@"File"];
    [fileMenu addItemWithTitle:@"New"   action:@selector(newDocument:)  keyEquivalent:@"n"];
    NSMenuItem *newWindowItem = [fileMenu addItemWithTitle:@"New Window"
                                                    action:@selector(newWindow:)
                                             keyEquivalent:@"n"];
    newWindowItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [fileMenu addItemWithTitle:@"Open…" action:@selector(openDocument:) keyEquivalent:@"o"];
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [fileMenu addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [fileMenu addItemWithTitle:@"Save"  action:@selector(saveDocument:) keyEquivalent:@"s"];
    NSMenuItem *saveAs = [fileMenu addItemWithTitle:@"Save As…"
                                             action:@selector(saveDocumentAs:)
                                      keyEquivalent:@"s"];
    saveAs.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    NSMenuItem *revertItem = [fileMenu addItemWithTitle:@"Revert to Saved"
                                                 action:@selector(revertDocumentToSaved:)
                                          keyEquivalent:@""];
    revertItem.target = nil;
    [fileMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *printItem = [fileMenu addItemWithTitle:@"Print…" action:@selector(printDocument:) keyEquivalent:@"p"];
    printItem.target = nil;
    [fileMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *exportItem = [fileMenu addItemWithTitle:@"Export" action:nil keyEquivalent:@""];
    NSMenu *exportMenu = [[NSMenu alloc] initWithTitle:@"Export"];
    [exportMenu addItemWithTitle:@"Export as HTML…"  action:@selector(exportAsHTML:)  keyEquivalent:@""];
    [exportMenu addItemWithTitle:@"Export as PDF…"   action:@selector(exportAsPDF:)   keyEquivalent:@""];
    [exportMenu addItemWithTitle:@"Export as Word…"  action:@selector(exportAsWord:)  keyEquivalent:@""];
    [exportMenu addItemWithTitle:@"Export as ePub…"  action:@selector(exportAsEPUB:)  keyEquivalent:@""];
    [exportMenu addItemWithTitle:@"Export as LaTeX…" action:@selector(exportAsLatex:) keyEquivalent:@""];
    for (NSMenuItem *it in exportMenu.itemArray) it.target = nil;
    exportItem.submenu = exportMenu;
    [fileMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *recentItem = [fileMenu addItemWithTitle:@"Open Recent" action:nil keyEquivalent:@""];
    NSMenu *recentSubmenu = [[NSMenu alloc] initWithTitle:@"Open Recent"];
    recentSubmenu.delegate = (id)NSApp.delegate;   // the app delegate rebuilds it
    recentItem.submenu = recentSubmenu;
    fileItem.submenu = fileMenu;

    // Edit menu
    NSMenuItem *editItem = [main addItemWithTitle:@"Edit" action:nil keyEquivalent:@""];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editMenu addItemWithTitle:@"Undo"       action:@selector(undo:)      keyEquivalent:@"z"];
    [editMenu addItemWithTitle:@"Redo"       action:@selector(redo:)      keyEquivalent:@"Z"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"Cut"        action:@selector(cut:)       keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Copy"       action:@selector(copy:)      keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Paste"      action:@selector(paste:)     keyEquivalent:@"v"];
    NSMenuItem *pasteMatchItem = [editMenu addItemWithTitle:@"Paste and Match Style"
                                                     action:@selector(pasteAsPlainText:)
                                              keyEquivalent:@"v"];
    pasteMatchItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [editMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    [editMenu addItem:[NSMenuItem separatorItem]];

    // Find submenu
    NSMenuItem *findItem = [editMenu addItemWithTitle:@"Find" action:nil keyEquivalent:@""];
    NSMenu *findMenu = [[NSMenu alloc] initWithTitle:@"Find"];
    NSMenuItem *findPanelItem = [findMenu addItemWithTitle:@"Find…"
                                                    action:@selector(showFindReplace:)
                                             keyEquivalent:@"f"];
    findPanelItem.target = nil;
    NSMenuItem *findNextItem = [findMenu addItemWithTitle:@"Find Next"
                                                   action:@selector(findNextOccurrence:)
                                            keyEquivalent:@"g"];
    findNextItem.target = nil;
    NSMenuItem *findPrevItem = [findMenu addItemWithTitle:@"Find Previous"
                                                   action:@selector(findPreviousOccurrence:)
                                            keyEquivalent:@"G"];
    findPrevItem.target = nil;
    NSMenuItem *useSelItem = [findMenu addItemWithTitle:@"Use Selection for Find"
                                                 action:@selector(useSelectionForFind:)
                                          keyEquivalent:@"e"];
    useSelItem.target = nil;
    NSMenuItem *jumpSelItem = [findMenu addItemWithTitle:@"Jump to Selection"
                                                  action:@selector(jumpToSelection:)
                                           keyEquivalent:@"j"];
    jumpSelItem.target = nil;
    findItem.submenu = findMenu;
    [editMenu addItem:[NSMenuItem separatorItem]];

    // Spelling and Grammar submenu
    NSMenuItem *spellingItem = [editMenu addItemWithTitle:@"Spelling and Grammar" action:nil keyEquivalent:@""];
    NSMenu *spellingMenu = [[NSMenu alloc] initWithTitle:@"Spelling and Grammar"];
    [spellingMenu addItemWithTitle:@"Show Spelling and Grammar" action:@selector(showGuessPanel:) keyEquivalent:@":"];
    [spellingMenu addItemWithTitle:@"Check Document Now"        action:@selector(checkSpelling:)  keyEquivalent:@";"];
    [spellingMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *spellCheckItem = [spellingMenu addItemWithTitle:@"Check Spelling While Typing"
                                                         action:@selector(toggleSpellChecking:)
                                                  keyEquivalent:@""];
    spellCheckItem.target = nil;
    [spellingMenu addItemWithTitle:@"Check Grammar With Spelling"    action:@selector(toggleGrammarChecking:)             keyEquivalent:@""];
    [spellingMenu addItemWithTitle:@"Correct Spelling Automatically" action:@selector(toggleAutomaticSpellingCorrection:) keyEquivalent:@""];
    spellingItem.submenu = spellingMenu;

    // Transformations submenu
    NSMenuItem *transformItem = [editMenu addItemWithTitle:@"Transformations" action:nil keyEquivalent:@""];
    NSMenu *transformMenu = [[NSMenu alloc] initWithTitle:@"Transformations"];
    [transformMenu addItemWithTitle:@"Make Upper Case" action:@selector(uppercaseWord:)  keyEquivalent:@""];
    [transformMenu addItemWithTitle:@"Make Lower Case" action:@selector(lowercaseWord:)  keyEquivalent:@""];
    [transformMenu addItemWithTitle:@"Capitalize"      action:@selector(capitalizeWord:) keyEquivalent:@""];
    transformItem.submenu = transformMenu;
    [editMenu addItem:[NSMenuItem separatorItem]];

    [editMenu addItemWithTitle:@"Start Dictation…" action:@selector(startDictation:) keyEquivalent:@""];
    NSMenuItem *emojiItem = [editMenu addItemWithTitle:@"Emoji & Symbols"
                                                action:@selector(orderFrontCharacterPalette:)
                                         keyEquivalent:@" "];
    emojiItem.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagCommand;
    editItem.submenu = editMenu;

    // Format menu
    NSMenuItem *formatItem = [main addItemWithTitle:@"Format" action:nil keyEquivalent:@""];
    NSMenu *formatMenu = [[NSMenu alloc] initWithTitle:@"Format"];

    // Inline formatting at top
    NSMenuItem *boldFmt = [formatMenu addItemWithTitle:@"Bold" action:@selector(toggleBoldface:) keyEquivalent:@"b"];
    boldFmt.target = nil;
    NSMenuItem *italicFmt = [formatMenu addItemWithTitle:@"Italic" action:@selector(toggleItalic:) keyEquivalent:@"i"];
    italicFmt.target = nil;
    NSMenuItem *underlineFmt = [formatMenu addItemWithTitle:@"Underline" action:@selector(toggleUnderline:) keyEquivalent:@"u"];
    underlineFmt.target = nil;
    NSMenuItem *strikeFmt = [formatMenu addItemWithTitle:@"Strikethrough" action:@selector(toggleStrikethrough:) keyEquivalent:@""];
    strikeFmt.target = nil;
    [formatMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *alignLeftFmt = [formatMenu addItemWithTitle:@"Align Left" action:@selector(alignLeft:) keyEquivalent:@""];
    alignLeftFmt.target = nil;
    NSMenuItem *alignCenterFmt = [formatMenu addItemWithTitle:@"Align Center" action:@selector(alignCenter:) keyEquivalent:@""];
    alignCenterFmt.target = nil;
    NSMenuItem *alignRightFmt = [formatMenu addItemWithTitle:@"Align Right" action:@selector(alignRight:) keyEquivalent:@""];
    alignRightFmt.target = nil;
    [formatMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *fontPanelItem = [formatMenu addItemWithTitle:@"Show Fonts…" action:@selector(orderFrontFontPanel:) keyEquivalent:@"t"];
    fontPanelItem.target = nil;
    [formatMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *styleItem = [formatMenu addItemWithTitle:@"Paragraph Style" action:nil keyEquivalent:@""];
    NSMenu *styleMenu = [[NSMenu alloc] initWithTitle:@"Paragraph Style"];
    NSArray *styleNames = @[@"Normal Text", @"Heading 1", @"Heading 2",
                            @"Heading 3", @"Heading 4", @"Heading 5", @"Heading 6"];
    for (NSUInteger i = 0; i < styleNames.count; i++) {
        NSMenuItem *si = [styleMenu addItemWithTitle:styleNames[i]
                                             action:@selector(applyParagraphStyle:)
                                      keyEquivalent:@""];
        si.tag    = (NSInteger)i;
        si.target = nil;
    }
    styleItem.submenu = styleMenu;

    [formatMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *familyItem = [formatMenu addItemWithTitle:@"Font" action:nil keyEquivalent:@""];
    NSMenu *familyMenu = [[NSMenu alloc] initWithTitle:@"Font"];
    NSMenuItem *monoItem  = [familyMenu addItemWithTitle:@"Monospaced"
                                                  action:@selector(setFontMono:)
                                           keyEquivalent:@""];
    NSMenuItem *sansItem  = [familyMenu addItemWithTitle:@"Sans-Serif"
                                                  action:@selector(setFontSans:)
                                           keyEquivalent:@""];
    NSMenuItem *serifItem = [familyMenu addItemWithTitle:@"Serif"
                                                  action:@selector(setFontSerif:)
                                           keyEquivalent:@""];
    for (NSMenuItem *it in @[monoItem, sansItem, serifItem]) it.target = nil;
    familyItem.submenu = familyMenu;

    NSMenuItem *sizeItem = [formatMenu addItemWithTitle:@"Size" action:nil keyEquivalent:@""];
    NSMenu *sizeMenu = [[NSMenu alloc] initWithTitle:@"Size"];
    NSMenuItem *biggerItem  = [sizeMenu addItemWithTitle:@"Bigger"
                                                  action:@selector(fontSizeUp:)
                                           keyEquivalent:@"+"];
    NSMenuItem *smallerItem = [sizeMenu addItemWithTitle:@"Smaller"
                                                  action:@selector(fontSizeDown:)
                                           keyEquivalent:@"-"];
    biggerItem.target  = self;
    smallerItem.target = nil;
    [sizeMenu addItem:[NSMenuItem separatorItem]];
    for (NSNumber *pt in @[@10, @12, @14, @16, @18, @24, @36]) {
        NSMenuItem *it = [sizeMenu addItemWithTitle:[NSString stringWithFormat:@"%@ pt", pt]
                                            action:@selector(setFontSize:)
                                     keyEquivalent:@""];
        it.tag    = pt.integerValue;
        it.target = nil;
    }
    sizeItem.submenu = sizeMenu;

    [formatMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *spacingItem = [formatMenu addItemWithTitle:@"Line Spacing"
                                                    action:nil
                                             keyEquivalent:@""];
    NSMenu *spacingMenu = [[NSMenu alloc] initWithTitle:@"Line Spacing"];
    NSDictionary *spacings = @{
        @"Tight (1.0)":   @0.0,
        @"Normal (1.2)":  @3.0,
        @"Relaxed (1.5)": @7.0,
        @"Double (2.0)":  @14.0
    };
    NSArray *spacingOrder = @[@"Tight (1.0)", @"Normal (1.2)", @"Relaxed (1.5)", @"Double (2.0)"];
    for (NSString *label in spacingOrder) {
        NSMenuItem *it = [spacingMenu addItemWithTitle:label
                                               action:@selector(setLineSpacing:)
                                        keyEquivalent:@""];
        it.tag    = (NSInteger)([spacings[label] doubleValue] * 10);
        it.target = nil;
    }
    spacingItem.submenu = spacingMenu;

    [formatMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *colorItem = [formatMenu addItemWithTitle:@"Text Color…"
                                                  action:@selector(showTextColorPicker:)
                                           keyEquivalent:@""];
    colorItem.target = nil;
    NSMenuItem *resetColorItem = [formatMenu addItemWithTitle:@"Reset Text Color"
                                                       action:@selector(resetTextColor:)
                                                keyEquivalent:@""];
    resetColorItem.target = nil;

    formatItem.submenu = formatMenu;

    // View menu
    NSMenuItem *viewItem = [main addItemWithTitle:@"View" action:nil keyEquivalent:@""];
    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:@"View"];

    NSMenuItem *lineNumItem = [viewMenu addItemWithTitle:@"Toggle Line Numbers"
                                                  action:@selector(toggleLineNumbers:)
                                           keyEquivalent:@"l"];
    lineNumItem.target = nil;
    lineNumItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;

    NSMenuItem *twItem = [viewMenu addItemWithTitle:@"Typewriter Mode"
                                             action:@selector(toggleTypewriterMode:)
                                      keyEquivalent:@"t"];
    twItem.target = nil;
    twItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;

    NSMenuItem *focusItem = [viewMenu addItemWithTitle:@"Focus Mode"
                                                action:@selector(toggleFocusMode:)
                                         keyEquivalent:@"f"];
    focusItem.target = nil;
    focusItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;

    [viewMenu addItem:[NSMenuItem separatorItem]];

    // Title ("Show Preview" / "Show Editor") is set per key window in
    // validateMenuItem:. target nil → routes to the focused window.
    [viewMenu addItemWithTitle:@"Show Preview"
                        action:@selector(toggleEditPreview:)
                 keyEquivalent:@"\\"];

    [viewMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *previewBigger  = [viewMenu addItemWithTitle:@"Preview Larger"
                                                     action:@selector(previewFontSizeUp:)
                                              keyEquivalent:@"="];
    NSMenuItem *previewSmaller = [viewMenu addItemWithTitle:@"Preview Smaller"
                                                     action:@selector(previewFontSizeDown:)
                                              keyEquivalent:@"-"];
    NSMenuItem *previewActual  = [viewMenu addItemWithTitle:@"Preview Actual Size"
                                                     action:@selector(previewFontSizeReset:)
                                              keyEquivalent:@"0"];
    for (NSMenuItem *it in @[previewBigger, previewSmaller, previewActual]) {
        it.target = nil;
        it.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    }

    [viewMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *toolbarItem = [viewMenu addItemWithTitle:@"Show/Hide Toolbar"
                                                  action:@selector(toggleToolbarShown:)
                                           keyEquivalent:@"t"];
    toolbarItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;

    viewItem.submenu = viewMenu;

    // Window menu
    NSMenuItem *windowItem = [main addItemWithTitle:@"Window" action:nil keyEquivalent:@""];
    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:@"Window"];
    [windowMenu addItemWithTitle:@"Minimize"        action:@selector(miniaturize:) keyEquivalent:@"m"];
    [windowMenu addItemWithTitle:@"Zoom"            action:@selector(zoom:)        keyEquivalent:@""];
    [windowMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *fsItem = [windowMenu addItemWithTitle:@"Enter Full Screen"
                                               action:@selector(toggleFullScreen:)
                                        keyEquivalent:@"f"];
    fsItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagControl;
    [windowMenu addItem:[NSMenuItem separatorItem]];
    [windowMenu addItemWithTitle:@"Bring All to Front" action:@selector(arrangeInFront:) keyEquivalent:@""];
    windowItem.submenu = windowMenu;
    [NSApp setWindowsMenu:windowMenu];

    (void)boldFmt; (void)italicFmt; (void)underlineFmt; (void)strikeFmt;
    (void)alignLeftFmt; (void)alignCenterFmt; (void)alignRightFmt;
    (void)fontPanelItem;
}

// ── NSTextViewDelegate ────────────────────────────────────

- (BOOL)textViewHandleImagePaste:(NSTextView *)textView {
    (void)textView;
    if (![_fileFormat isEqualToString:@"md"]) return NO;

    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    NSData *imgData = nil;
    BOOL isTIFF = NO;

    if ([pb canReadItemWithDataConformingToTypes:@[NSPasteboardTypePNG]]) {
        imgData = [pb dataForType:NSPasteboardTypePNG];
    } else if ([pb canReadItemWithDataConformingToTypes:@[NSPasteboardTypeTIFF]]) {
        imgData = [pb dataForType:NSPasteboardTypeTIFF];
        isTIFF = YES;
    }

    if (!imgData) return NO;

    if (!_currentFilePath) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText     = @"Save Document First";
        alert.informativeText = @"Save your document before pasting images so the assets folder can be created next to it.";
        [alert addButtonWithTitle:@"OK"];
        [alert runModal];
        return YES;
    }

    NSString *docDir    = [_currentFilePath stringByDeletingLastPathComponent];
    NSString *assetsDir = [docDir stringByAppendingPathComponent:@"assets"];
    NSError  *err       = nil;
    [[NSFileManager defaultManager] createDirectoryAtPath:assetsDir
                                withIntermediateDirectories:YES
                                                 attributes:nil
                                                      error:&err];
    if (err) { [self showError:@"Could not create assets folder."]; return YES; }

    NSData *pngData = imgData;
    if (isTIFF) {
        NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:imgData];
        pngData = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    }
    if (!pngData) { [self showError:@"Could not convert image to PNG."]; return YES; }

    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"yyyyMMdd-HHmmss";
    NSString *base     = [NSString stringWithFormat:@"image-%@", [df stringFromDate:[NSDate date]]];
    NSString *filename = [base stringByAppendingPathExtension:@"png"];
    NSString *filepath = [assetsDir stringByAppendingPathComponent:filename];
    NSInteger seq = 1;
    while ([[NSFileManager defaultManager] fileExistsAtPath:filepath]) {
        filename = [[NSString stringWithFormat:@"%@-%ld", base, (long)seq++]
                       stringByAppendingPathExtension:@"png"];
        filepath = [assetsDir stringByAppendingPathComponent:filename];
    }

    if (![pngData writeToFile:filepath atomically:YES]) {
        [self showError:@"Could not save image to assets folder."];
        return YES;
    }

    NSString *mdRef = [NSString stringWithFormat:@"![](assets/%@)", filename];
    NSRange sel = _textView.selectedRange;
    if ([_textView shouldChangeTextInRange:sel replacementString:mdRef]) {
        [_textView.textStorage replaceCharactersInRange:sel withString:mdRef];
        [_textView didChangeText];
        [_textView setSelectedRange:NSMakeRange(sel.location + mdRef.length, 0)];
    }
    return YES;
}

- (void)textDidChange:(NSNotification *)note {
    if (!_isDirty) {
        _isDirty = YES;
        [self updateTitle];
    }
    [_rulerView setNeedsDisplay:YES];
    [self updateStatusBar];
    if (!_isHighlighting && ![self isRichTextMode]) {
        _suppressSelectionFormat = YES;
        [self scheduleWYSIWYMFormatting];
    }
    [self schedulePreviewUpdate];
    if (_typewriterMode && _editMode) [self scrollCursorToCenter];
}

// Coalesce reformatting so fast typing triggers one full-document pass per
// pause instead of one per keystroke. Correctness is unchanged; only timing.
- (void)scheduleWYSIWYMFormatting {
    [_formatTimer invalidate];
    _formatTimer = [NSTimer scheduledTimerWithTimeInterval:0.08
                                                    target:self
                                                  selector:@selector(applyWYSIWYMFormatting)
                                                  userInfo:nil
                                                   repeats:NO];
}

- (void)textViewDidChangeSelection:(NSNotification *)note {
    [self updateStatusBar];
    if (_typewriterMode && _editMode) [self scrollCursorToCenter];
    if (_focusMode && _editMode) [self applyFocusMode];
    if (!_isHighlighting && ![self isRichTextMode] && _editMode) {
        if (_suppressSelectionFormat) {
            _suppressSelectionFormat = NO;
        } else {
            __weak EditorWindowController *weakSelf = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                EditorWindowController *s = weakSelf;
                if (s && !s->_isHighlighting && ![s isRichTextMode] && s->_editMode)
                    [s applyWYSIWYMFormatting];
            });
        }
    }
    if (_headingStylePopup && [self isRichTextMode] && _editMode) {
        NSUInteger pos = _textView.selectedRange.location;
        if (pos < _textView.textStorage.length || pos == 0) {
            NSUInteger safePos = MIN(pos, _textView.textStorage.length > 0 ? _textView.textStorage.length - 1 : 0);
            NSFont *font = [_textView.textStorage attribute:NSFontAttributeName atIndex:safePos effectiveRange:nil];
            CGFloat sz = font ? font.pointSize : 12.0;
            NSInteger tag = 0;
            if (sz >= 24) tag = 1;
            else if (sz >= 19) tag = 2;
            else if (sz >= 16) tag = 3;
            else if (sz >= 13) tag = 4;
            [_headingStylePopup selectItemWithTag:tag];
        }
    }
}

// ── Actions ───────────────────────────────────────────────

- (void)dropTargetDidReceiveFile:(NSString *)path {
    // Dropping a file replaces the current document, so honor the same
    // unsaved-changes guard that Open and "Open With" use.
    if (_isDirty && ![self confirmDiscardWithAction:@"open another file"]) return;
    [self loadFileAtPath:path];
}

// Looks at the first bytes of a file. Returns @"docx" (zip with Word parts),
// @"doc" (OLE compound file), @"binary" (other zip, or NUL bytes without a
// UTF-16 byte-order mark), or nil when it looks like text.
- (NSString *)sniffedFormatAtPath:(NSString *)path {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    NSData *head = [fh readDataOfLength:64 * 1024];
    [fh closeFile];
    if (head.length < 4) return nil;
    const unsigned char *b = (const unsigned char *)head.bytes;
    if (b[0] == 'P' && b[1] == 'K' && b[2] == 3 && b[3] == 4) {
        NSData *word = [@"word/" dataUsingEncoding:NSASCIIStringEncoding];
        return [head rangeOfData:word options:0 range:NSMakeRange(0, head.length)].location != NSNotFound
            ? @"docx" : @"binary";
    }
    static const unsigned char ole[8] = {0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1};
    if (head.length >= 8 && memcmp(b, ole, 8) == 0) return @"doc";
    BOOL utf16BOM = (b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF);
    if (!utf16BOM && memchr(b, 0, head.length)) return @"binary";
    return nil;
}

- (BOOL)loadFileAtPath:(NSString *)path {
    static const long long kMaxFileSize = 100LL * 1024 * 1024;
    NSNumber *fileSize = [[NSFileManager defaultManager]
        attributesOfItemAtPath:path error:nil][NSFileSize];
    if (fileSize && fileSize.longLongValue > kMaxFileSize) {
        NSAlert *sizeAlert = [[NSAlert alloc] init];
        sizeAlert.messageText = @"File Too Large";
        sizeAlert.informativeText = [NSString stringWithFormat:
            @"This file is %lld MB. Opening very large files may use excessive memory. Continue?",
            fileSize.longLongValue / (1024 * 1024)];
        [sizeAlert addButtonWithTitle:@"Cancel"];
        [sizeAlert addButtonWithTitle:@"Open Anyway"];
        if ([sizeAlert runModal] == NSAlertFirstButtonReturn) return NO;
    }

    NSString *ext  = path.pathExtension.lowercaseString;
    NSError  *err  = nil;

    // Trust the file's contents over its name: a Word file without its
    // extension opens as Word, and binary files are refused, because saving
    // one decoded as text would destroy it.
    NSString *sniffed = [self sniffedFormatAtPath:path];
    if ([sniffed isEqualToString:@"binary"]) {
        [self showError:[NSString stringWithFormat:
            @"“%@” isn’t a text, Markdown or Word file, so Notepad can’t open it.",
            path.lastPathComponent]];
        return NO;
    }
    if (sniffed) ext = sniffed;

    if ([ext isEqualToString:@"docx"] || [ext isEqualToString:@"doc"]) {
        _fileFormat = ext;
        NSURL *url  = [NSURL fileURLWithPath:path];
        NSString *docType = [ext isEqualToString:@"docx"]
            ? NSOfficeOpenXMLTextDocumentType
            : NSDocFormatTextDocumentType;
        NSDictionary *docAttrs = nil;
        NSAttributedString *attrStr = [[NSAttributedString alloc]
            initWithURL:url
                options:@{NSDocumentTypeDocumentAttribute: docType}
     documentAttributes:&docAttrs
                  error:&err];
        if (err || !attrStr) {
            [self showError:[NSString stringWithFormat:@"Could not open file:\n%@",
                err.localizedDescription ?: @"Unknown error"]];
            return NO;
        }
        _textView.richText = YES;
        [_textView.textStorage setAttributedString:attrStr];
        [_textView.undoManager removeAllActions];
        _currentFilePath = path;
        _isDirty = NO;
        [self applyTheme];
        [self fixDocxColorsForDarkMode];
        [self updateTitle];
        [self updateStatusBar];
        [[NSDocumentController sharedDocumentController] noteNewRecentDocumentURL:[NSURL fileURLWithPath:path]];
        return YES;
    }

    // Plain text / Markdown / HTML
    if ([ext isEqualToString:@"md"] || [ext isEqualToString:@"markdown"])      _fileFormat = @"md";
    else if ([ext isEqualToString:@"html"] || [ext isEqualToString:@"htm"])    _fileFormat = @"html";
    else                                                                        _fileFormat = @"txt";
    // Try the system's encoding detection first (handles BOMs, UTF-16, etc.),
    // then fall back to UTF-8 and finally Latin-1 (which accepts any byte stream).
    NSStringEncoding usedEncoding = 0;
    NSString *text = [NSString stringWithContentsOfFile:path usedEncoding:&usedEncoding error:&err];
    if (!text) {
        err = nil;
        text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&err];
    }
    if (!text) {
        err = nil;
        text = [NSString stringWithContentsOfFile:path encoding:NSISOLatin1StringEncoding error:&err];
    }
    if (err || !text) {
        [self showError:[NSString stringWithFormat:@"Could not open file:\n%@",
            err.localizedDescription ?: @"Unknown error"]];
        return NO;
    }
    text = [text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    text = [text stringByReplacingOccurrencesOfString:@"\r"   withString:@"\n"];

    _textView.richText = NO;
    [_textView.textStorage replaceCharactersInRange:NSMakeRange(0, _textView.string.length)
                                         withString:text];
    [_textView.undoManager removeAllActions];
    _currentFilePath = path;
    _isDirty = NO;
    [self applyFont];
    _previewResetScroll = YES;
    [self schedulePreviewUpdate];
    [self updateTitle];
    [self updateStatusBar];
    [[NSDocumentController sharedDocumentController] noteNewRecentDocumentURL:[NSURL fileURLWithPath:path]];
    return YES;
}

- (BOOL)doSave {
    return _currentFilePath ? [self writeToPath:_currentFilePath] : [self doSaveAs];
}

- (IBAction)saveDocument:(id)sender {
    [self doSave];
}

- (BOOL)doSaveAs {
    NSSavePanel *panel = [NSSavePanel savePanel];
    NSString *defaultName;
    if (_currentFilePath) {
        defaultName = _currentFilePath.lastPathComponent;
    } else if ([_fileFormat isEqualToString:@"doc"]) {
        defaultName = @"Untitled.docx";
    } else if ([_fileFormat isEqualToString:@"docx"]) {
        defaultName = @"Untitled.docx";
    } else if ([_fileFormat isEqualToString:@"md"]) {
        defaultName = @"Untitled.md";
    } else {
        defaultName = @"Untitled.txt";
    }
    panel.nameFieldStringValue = defaultName;

    if ([panel runModal] != NSModalResponseOK) return NO;
    NSString *prevPath   = _currentFilePath;
    NSString *prevFormat = _fileFormat;
    _currentFilePath = panel.URL.path;

    // Derive format from chosen extension
    NSString *newExt = _currentFilePath.pathExtension.lowercaseString;
    if ([newExt isEqualToString:@"docx"])                                         _fileFormat = @"docx";
    else if ([newExt isEqualToString:@"doc"])                                     _fileFormat = @"doc";
    else if ([newExt isEqualToString:@"md"] || [newExt isEqualToString:@"markdown"]) _fileFormat = @"md";
    else if ([newExt isEqualToString:@"html"] || [newExt isEqualToString:@"htm"])    _fileFormat = @"html";
    else                                                                           _fileFormat = @"txt";

    if (![self writeToPath:_currentFilePath]) {
        _currentFilePath = prevPath;
        _fileFormat      = prevFormat;
        return NO;
    }
    return YES;
}

- (IBAction)saveDocumentAs:(id)sender {
    [self doSaveAs];
}

- (BOOL)writeToPath:(NSString *)path {
    if ([_fileFormat isEqualToString:@"doc"]) {
        [self showError:@".doc files are read-only.\nUse File > Save As… to save as .docx or .txt."];
        return NO;
    }

    if ([_fileFormat isEqualToString:@"docx"]) {
        // Rich-text mode: save attributed string directly.
        // Plain-text mode (e.g. TXT saved-as DOCX): wrap in a body-font attributed string.
        NSAttributedString *attrStr = [self isRichTextMode]
            ? _textView.textStorage
            : [[NSAttributedString alloc] initWithString:_textView.string
                                              attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:12]}];
        NSError *err = nil;
        NSData *data = [attrStr dataFromRange:NSMakeRange(0, attrStr.length)
                           documentAttributes:@{NSDocumentTypeDocumentAttribute: NSOfficeOpenXMLTextDocumentType}
                                        error:&err];
        if (!data || err) {
            [self showError:[NSString stringWithFormat:@"Could not build DOCX:\n%@",
                err.localizedDescription ?: @"Unknown error"]];
            return NO;
        }
        if (![data writeToFile:path atomically:YES]) {
            [self showError:@"Could not write file."];
            return NO;
        }
        _isDirty = NO;
        [self updateTitle];
        return YES;
    }

    // txt / md plain-text save
    NSFileManager *fm = [NSFileManager defaultManager];
    NSNumber *origPerms = [fm attributesOfItemAtPath:path error:nil][NSFilePosixPermissions];

    NSError *err = nil;
    BOOL ok = [_textView.string writeToFile:path
                                 atomically:YES
                                   encoding:NSUTF8StringEncoding
                                      error:&err];
    if (!ok) {
        err = nil;
        ok = [_textView.string writeToFile:path
                                atomically:NO
                                  encoding:NSUTF8StringEncoding
                                     error:&err];
    }
    if (!ok) {
        [self showError:[NSString stringWithFormat:@"Could not save:\n%@", err.localizedDescription]];
        return NO;
    }
    if (origPerms)
        [fm setAttributes:@{NSFilePosixPermissions: origPerms} ofItemAtPath:path error:nil];

    _isDirty = NO;
    [self updateTitle];
    return YES;
}

- (IBAction)showFindReplace:(id)sender {
    [_findReplace showPanel];
}

- (IBAction)findNextOccurrence:(id)sender {
    if (_findReplace.findField.stringValue.length == 0) { [_findReplace showPanel]; return; }
    [_findReplace findNext:sender];
}

- (IBAction)findPreviousOccurrence:(id)sender {
    if (_findReplace.findField.stringValue.length == 0) { [_findReplace showPanel]; return; }
    [_findReplace findPrevious:sender];
}

- (IBAction)useSelectionForFind:(id)sender {
    NSRange sel = _textView.selectedRange;
    if (sel.length == 0) return;
    [_findReplace setFindString:[_textView.string substringWithRange:sel]];
    [_findReplace showPanel];
}

- (IBAction)jumpToSelection:(id)sender {
    [_textView scrollRangeToVisible:_textView.selectedRange];
}

- (IBAction)revertDocumentToSaved:(id)sender {
    if (!_currentFilePath) return;
    if (_isDirty) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"Revert to Saved";
        alert.informativeText = [NSString stringWithFormat:
            @"Revert to the saved version of \"%@\"? Your current changes will be lost.",
            _currentFilePath.lastPathComponent];
        [alert addButtonWithTitle:@"Revert"];
        [alert addButtonWithTitle:@"Cancel"];
        if ([alert runModal] != NSAlertFirstButtonReturn) return;
    }
    [self loadFileAtPath:_currentFilePath];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(revertDocumentToSaved:)) return _currentFilePath != nil;
    if (item.action == @selector(findNextOccurrence:) ||
        item.action == @selector(findPreviousOccurrence:))
        return _findReplace.findField.stringValue.length > 0;
    // HTML and PDF export natively (no external tool), so they only need a
    // plain-text/Markdown document. Word/ePub/LaTeX still require Pandoc.
    if (item.action == @selector(exportAsHTML:) ||
        item.action == @selector(exportAsPDF:))
        return ![self isRichTextMode];
    if (item.action == @selector(exportAsWord:)  ||
        item.action == @selector(exportAsEPUB:)  ||
        item.action == @selector(exportAsLatex:))
        return ![self isRichTextMode] && [self findPandoc] != nil;
    if (item.action == @selector(toggleBoldface:) || item.action == @selector(toggleItalic:) ||
        item.action == @selector(toggleUnderline:) || item.action == @selector(toggleStrikethrough:))
        return [self canApplyInlineStyle:item.action];
    if (item.action == @selector(toggleTypewriterMode:)) {
        item.state = _typewriterMode ? NSControlStateValueOn : NSControlStateValueOff;
        return YES;
    }
    if (item.action == @selector(toggleFocusMode:)) {
        item.state = _focusMode ? NSControlStateValueOn : NSControlStateValueOff;
        return ![self isRichTextMode];
    }
    if (item.action == @selector(toggleEditPreview:)) {
        item.title = _editMode ? @"Show Preview" : @"Show Editor";
        return YES;
    }
    return YES;
}

// ── Dark Mode DOCX Color Fix ──────────────────────────────

- (void)fixDocxColorsForDarkMode {
    if (![self isDarkMode]) return;
    NSColor *light = [self iaTextColor];
    NSTextStorage *ts = _textView.textStorage;
    [ts beginEditing];
    [ts enumerateAttribute:NSForegroundColorAttributeName inRange:NSMakeRange(0, ts.length)
                   options:0 usingBlock:^(id val, NSRange r, BOOL *stop) {
        (void)stop;
        if (!val) return;
        NSColor *c = [(NSColor *)val colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
        if (c && c.redComponent < 0.25 && c.greenComponent < 0.25 && c.blueComponent < 0.25)
            [ts addAttribute:NSForegroundColorAttributeName value:light range:r];
    }];
    [ts endEditing];
}

// ── Print ────────────────────────────────────────────────

- (IBAction)printDocument:(id)sender {
    NSPrintOperation *op = [NSPrintOperation printOperationWithView:_textView];
    [op runOperationModalForWindow:self.window delegate:nil didRunSelector:nil contextInfo:nil];
}

// ── Spell Checking ────────────────────────────────────────

- (IBAction)toggleSpellChecking:(id)sender {
    BOOL on = !_textView.continuousSpellCheckingEnabled;
    _textView.continuousSpellCheckingEnabled = on;
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:kSpellCheckKey];
}

// ── Typewriter Mode ───────────────────────────────────────

- (IBAction)toggleTypewriterMode:(id)sender {
    _typewriterMode = !_typewriterMode;
    [[NSUserDefaults standardUserDefaults] setBool:_typewriterMode forKey:kTypewriterModeKey];
}

// ── Focus Mode ────────────────────────────────────────────
// Dims everything except the paragraph containing the insertion point. Uses
// the layout manager's temporary attributes, which affect display only, so the
// document text and its real attributes (and undo) are untouched.

- (IBAction)toggleFocusMode:(id)sender {
    (void)sender;
    _focusMode = !_focusMode;
    [[NSUserDefaults standardUserDefaults] setBool:_focusMode forKey:kFocusModeKey];
    [self applyFocusMode];
}

- (NSRange)focusedParagraphRange {
    NSString *s = _textView.string;
    NSRange sel = _textView.selectedRange;
    NSUInteger loc = (sel.location == NSNotFound) ? 0 : MIN(sel.location, s.length);
    return [s paragraphRangeForRange:NSMakeRange(loc, 0)];
}

- (void)applyFocusMode {
    NSLayoutManager *lm = _textView.layoutManager;
    NSUInteger len = _textView.string.length;
    NSRange whole = NSMakeRange(0, len);

    // Always clear first so turning the mode off (or in rich-text documents)
    // restores full contrast.
    [lm removeTemporaryAttribute:NSForegroundColorAttributeName forCharacterRange:whole];
    if (!_focusMode || [self isRichTextMode] || len == 0) return;

    NSColor *dim = [NSColor tertiaryLabelColor];
    [lm addTemporaryAttribute:NSForegroundColorAttributeName value:dim forCharacterRange:whole];
    NSRange focus = [self focusedParagraphRange];
    [lm removeTemporaryAttribute:NSForegroundColorAttributeName forCharacterRange:focus];
}

- (void)scrollCursorToCenter {
    NSRange sel = _textView.selectedRange;
    if (sel.location == NSNotFound) return;
    NSLayoutManager *lm = _textView.layoutManager;
    NSRect lineRect;
    // Cursor past end of laid-out glyphs (blank line after a trailing newline)
    if (sel.location >= _textView.string.length && !NSIsEmptyRect(lm.extraLineFragmentRect)) {
        lineRect = lm.extraLineFragmentRect;
    } else {
        NSRange gr = [lm glyphRangeForCharacterRange:NSMakeRange(sel.location, 0)
                                actualCharacterRange:nil];
        lineRect = [lm lineFragmentRectForGlyphAtIndex:gr.location effectiveRange:nil];
    }
    CGFloat cursorY = lineRect.origin.y + _textView.textContainerInset.height;
    CGFloat viewH = _scrollView.contentSize.height;
    CGFloat targetY = MAX(0, cursorY - viewH / 2.0);
    [_scrollView.contentView scrollToPoint:NSMakePoint(0, targetY)];
    [_scrollView reflectScrolledClipView:_scrollView.contentView];
}

// ── Preferences Window ────────────────────────────────────

- (IBAction)showPreferences:(id)sender {
    if (_prefsPanel) { [_prefsPanel makeKeyAndOrderFront:nil]; return; }
    _prefsPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,300,400)
                                             styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable
                                               backing:NSBackingStoreBuffered defer:NO];
    _prefsPanel.title = @"Preferences";
    [_prefsPanel center];
    NSView *cv = _prefsPanel.contentView;

    // Font Family
    NSTextField *famLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 352, 100, 20)];
    famLabel.stringValue = @"Font Family:"; famLabel.editable = NO; famLabel.bordered = NO;
    famLabel.backgroundColor = [NSColor clearColor];
    [cv addSubview:famLabel];
    NSPopUpButton *famPop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(120, 348, 160, 26)];
    [famPop addItemsWithTitles:@[@"Monospaced", @"Sans-Serif", @"Serif"]];
    [famPop selectItemWithTitle:[_fontFamily isEqualToString:@"sans"] ? @"Sans-Serif" :
                                 [_fontFamily isEqualToString:@"serif"] ? @"Serif" : @"Monospaced"];
    famPop.target = self; famPop.action = @selector(prefsFontFamilyChanged:);
    [cv addSubview:famPop];

    // Font Size
    NSTextField *szLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 312, 100, 20)];
    szLabel.stringValue = @"Font Size:"; szLabel.editable = NO; szLabel.bordered = NO;
    szLabel.backgroundColor = [NSColor clearColor];
    [cv addSubview:szLabel];
    NSTextField *szField = [[NSTextField alloc] initWithFrame:NSMakeRect(120, 310, 60, 24)];
    szField.doubleValue = _currentFontSize; szField.tag = 101;
    szField.target = self; szField.action = @selector(prefsFontSizeChanged:);
    [cv addSubview:szField];
    NSStepper *szStep = [[NSStepper alloc] initWithFrame:NSMakeRect(184, 310, 19, 24)];
    szStep.minValue = 8; szStep.maxValue = 72; szStep.increment = 1;
    szStep.doubleValue = _currentFontSize; szStep.tag = 102;
    szStep.target = self; szStep.action = @selector(prefsFontSizeChanged:);
    [cv addSubview:szStep];

    // Typewriter
    NSButton *twCheck = [[NSButton alloc] initWithFrame:NSMakeRect(20, 274, 260, 22)];
    [twCheck setButtonType:NSButtonTypeSwitch];
    twCheck.title = @"Typewriter Mode"; twCheck.state = _typewriterMode ? NSControlStateValueOn : NSControlStateValueOff;
    twCheck.target = self; twCheck.action = @selector(prefsTypewriterChanged:);
    [cv addSubview:twCheck];

    // Focus Mode
    NSButton *focusCheck = [[NSButton alloc] initWithFrame:NSMakeRect(20, 242, 260, 22)];
    [focusCheck setButtonType:NSButtonTypeSwitch];
    focusCheck.title = @"Focus Mode (dim all but current paragraph)";
    focusCheck.state = _focusMode ? NSControlStateValueOn : NSControlStateValueOff;
    focusCheck.target = self; focusCheck.action = @selector(prefsFocusModeChanged:);
    [cv addSubview:focusCheck];

    // Spell check
    NSButton *spCheck = [[NSButton alloc] initWithFrame:NSMakeRect(20, 210, 260, 22)];
    [spCheck setButtonType:NSButtonTypeSwitch];
    spCheck.title = @"Check Spelling While Typing";
    spCheck.state = _textView.continuousSpellCheckingEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    spCheck.target = self; spCheck.action = @selector(prefsSpellChanged:);
    [cv addSubview:spCheck];

    // Column Width
    NSTextField *colLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 178, 120, 20)];
    colLabel.stringValue = @"Column Width:"; colLabel.editable = NO; colLabel.bordered = NO;
    colLabel.backgroundColor = [NSColor clearColor];
    [cv addSubview:colLabel];
    NSTextField *colValue = [[NSTextField alloc] initWithFrame:NSMakeRect(210, 178, 70, 20)];
    colValue.stringValue = [NSString stringWithFormat:@"%.0f px", _columnWidth];
    colValue.editable = NO; colValue.bordered = NO; colValue.alignment = NSTextAlignmentRight;
    colValue.backgroundColor = [NSColor clearColor]; colValue.tag = 103;
    [cv addSubview:colValue];
    NSSlider *colSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(20, 150, 260, 22)];
    colSlider.minValue = kColumnWidthMin; colSlider.maxValue = kColumnWidthMax;
    colSlider.doubleValue = _columnWidth; colSlider.tag = 104;
    colSlider.target = self; colSlider.action = @selector(prefsColumnWidthChanged:);
    [cv addSubview:colSlider];

    // Word Goal (0 = off)
    NSTextField *goalLabel = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 110, 120, 20)];
    goalLabel.stringValue = @"Word Goal:"; goalLabel.editable = NO; goalLabel.bordered = NO;
    goalLabel.backgroundColor = [NSColor clearColor];
    [cv addSubview:goalLabel];
    NSInteger goal = [[NSUserDefaults standardUserDefaults] integerForKey:kWordGoalKey];
    NSTextField *goalField = [[NSTextField alloc] initWithFrame:NSMakeRect(120, 108, 70, 24)];
    goalField.integerValue = goal; goalField.tag = 105;
    goalField.target = self; goalField.action = @selector(prefsWordGoalChanged:);
    [cv addSubview:goalField];
    NSStepper *goalStep = [[NSStepper alloc] initWithFrame:NSMakeRect(194, 108, 19, 24)];
    goalStep.minValue = 0; goalStep.maxValue = 1000000; goalStep.increment = 50;
    goalStep.integerValue = goal; goalStep.tag = 106;
    goalStep.target = self; goalStep.action = @selector(prefsWordGoalChanged:);
    [cv addSubview:goalStep];
    NSTextField *goalHint = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 80, 260, 18)];
    goalHint.stringValue = @"0 turns the goal off."; goalHint.editable = NO; goalHint.bordered = NO;
    goalHint.backgroundColor = [NSColor clearColor]; goalHint.font = [NSFont systemFontOfSize:10];
    goalHint.textColor = [NSColor secondaryLabelColor];
    [cv addSubview:goalHint];

    [_prefsPanel makeKeyAndOrderFront:nil];
}

- (IBAction)prefsWordGoalChanged:(id)sender {
    NSView *cv = _prefsPanel.contentView;
    NSTextField *field = (NSTextField *)[cv viewWithTag:105];
    NSStepper   *step  = (NSStepper *)[cv viewWithTag:106];
    if ([sender isKindOfClass:[NSStepper class]])
        field.integerValue = step.integerValue;
    else
        step.integerValue = field.integerValue;
    NSInteger goal = MAX(0, field.integerValue);
    [[NSUserDefaults standardUserDefaults] setInteger:goal forKey:kWordGoalKey];
    [self updateStatusBar];
}

- (IBAction)prefsFocusModeChanged:(id)sender {
    _focusMode = ([(NSButton *)sender state] == NSControlStateValueOn);
    [[NSUserDefaults standardUserDefaults] setBool:_focusMode forKey:kFocusModeKey];
    [self applyFocusMode];
}

- (IBAction)prefsFontFamilyChanged:(id)sender {
    NSPopUpButton *pop = (NSPopUpButton *)sender;
    NSString *title = pop.titleOfSelectedItem;
    if ([title isEqualToString:@"Sans-Serif"]) _fontFamily = @"sans";
    else if ([title isEqualToString:@"Serif"])  _fontFamily = @"serif";
    else                                         _fontFamily = @"mono";
    [self applyFont];
}

- (IBAction)prefsFontSizeChanged:(id)sender {
    NSView *cv = _prefsPanel.contentView;
    NSTextField *field = (NSTextField *)[cv viewWithTag:101];
    NSStepper  *step  = (NSStepper *)[cv viewWithTag:102];
    if ([sender isKindOfClass:[NSStepper class]])
        field.doubleValue = step.doubleValue;
    else
        step.doubleValue = field.doubleValue;
    _currentFontSize = MAX(8, MIN(72, field.doubleValue));
    [self applyFont];
}

- (IBAction)prefsTypewriterChanged:(id)sender {
    _typewriterMode = ([(NSButton *)sender state] == NSControlStateValueOn);
    [[NSUserDefaults standardUserDefaults] setBool:_typewriterMode forKey:kTypewriterModeKey];
}

- (IBAction)prefsSpellChanged:(id)sender {
    BOOL on = ([(NSButton *)sender state] == NSControlStateValueOn);
    _textView.continuousSpellCheckingEnabled = on;
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:kSpellCheckKey];
}

- (IBAction)prefsColumnWidthChanged:(id)sender {
    _columnWidth = [(NSSlider *)sender doubleValue];
    [[NSUserDefaults standardUserDefaults] setDouble:_columnWidth forKey:kColumnWidthKey];
    NSTextField *valLabel = (NSTextField *)[_prefsPanel.contentView viewWithTag:103];
    valLabel.stringValue = [NSString stringWithFormat:@"%.0f px", _columnWidth];
    [self updateTextContainerInset];
}

// ── Edit / Preview Toggle ─────────────────────────────────

- (IBAction)toggleEditPreview:(id)sender {
    _editMode = !_editMode;
    _scrollView.hidden     = !_editMode;
    _previewWebView.hidden =  _editMode;
    _previewResetScroll = YES;
    if (!_editMode) [self updatePreview];
    else if (_focusMode) [self applyFocusMode];
}

- (void)schedulePreviewUpdate {
    [_previewTimer invalidate];
    _previewTimer = [NSTimer scheduledTimerWithTimeInterval:0.4
                                                     target:self
                                                   selector:@selector(updatePreview)
                                                   userInfo:nil
                                                    repeats:NO];
}

- (void)updatePreview {
    if (_editMode || [self isRichTextMode]) return;
    if (_previewResetScroll) {
        _previewResetScroll = NO;
        [self loadPreviewScrolledTo:0];
        return;
    }
    // Re-rendering (e.g. after a task box is clicked) keeps the reader's place.
    __weak EditorWindowController *weakSelf = self;
    [_previewWebView evaluateJavaScript:@"window.scrollY"
                      completionHandler:^(id result, NSError *error) {
        (void)error;
        EditorWindowController *s = weakSelf;
        if (!s || s->_editMode) return;
        double y = [result isKindOfClass:[NSNumber class]] ? [result doubleValue] : 0;
        [s loadPreviewScrolledTo:y];
    }];
}

- (void)loadPreviewScrolledTo:(double)scrollY {
    NSURL *baseURL = _currentFilePath
        ? [NSURL fileURLWithPath:[_currentFilePath stringByDeletingLastPathComponent]
                     isDirectory:YES]
        : nil;

    // HTML documents are rendered exactly as authored; only a tiny script is
    // appended to restore the reader's scroll position across re-renders.
    if ([self isHTMLMode]) {
        NSString *src = _textView.string ?: @"";
        NSString *doc = [src stringByAppendingFormat:
            @"<script>window.addEventListener('load',function(){window.scrollTo(0,%g);});</script>",
            scrollY];
        [_previewWebView loadHTMLString:doc baseURL:baseURL];
        return;
    }

    BOOL dark = [self isDarkMode];
    NSString *fg           = dark ? @"#FFFFFF" : @"#000000";
    NSString *bg           = dark ? @"#000000" : @"#FFFFFF";
    NSString *headingColor = dark ? @"#7FBBE0" : @"#2458A5";
    NSString *codeBg       = dark ? @"#242424" : @"#E8E6E3";
    NSString *borderColor  = dark ? @"#333333" : @"#C8C6C3";
    NSString *markBg       = dark ? @"#665200" : @"#FFE680";

    NSString *body = [self markdownToHTML:_textView.string];

    NSString *html = [NSString stringWithFormat:
        @"<html><head><meta charset='utf-8'><style>"
        "body{font-family:-apple-system,sans-serif;font-size:%gpx;line-height:1.7;"
        "max-width:none;margin:0;padding:32px 48px;color:%@;background:%@;}"
        "h1,h2,h3,h4,h5,h6{font-weight:700;margin-top:1.4em;margin-bottom:.3em;color:%@;}"
        "h1{font-size:1.7em;}h2{font-size:1.3em;}h3{font-size:1.1em;}"
        "p{margin:.5em 0;}"
        "code{font-family:Menlo,Monaco,monospace;background:%@;color:inherit;padding:1px 5px;font-size:.88em;border-radius:4px;}"
        "hr{border:none;border-top:1px solid %@;margin:1.2em 0;}"
        "del{opacity:.55;}"
        "mark{background:%@;color:inherit;padding:0 2px;border-radius:3px;}"
        "sub,sup{line-height:0;}"
        ".task{display:flex;align-items:baseline;gap:8px;margin:0 0 .3em 4px;}"
        ".task input{accent-color:%@;width:15px;height:15px;margin:0;"
        "transform:translateY(2px);cursor:pointer;flex:none;}"
        ".code-block{position:relative;border-radius:8px;margin:1em 0;overflow:hidden;}"
        ".code-pre{margin:0;padding:14px 44px 14px 16px;font-family:Menlo,Monaco,monospace;font-size:.88em;overflow-x:auto;white-space:pre-wrap;overflow-wrap:break-word;background:%@;color:inherit;}"
        ".copy-btn{position:absolute;top:6px;right:6px;border:none;border-radius:6px;"
        "width:28px;height:26px;padding:0;display:flex;align-items:center;justify-content:center;"
        "cursor:pointer;background:transparent;color:inherit;opacity:.45;transition:opacity .15s,background .15s;}"
        ".code-block:hover .copy-btn{opacity:1;}"
        ".copy-btn:hover{background:rgba(128,128,128,0.22);}"
        ".copy-btn .ic-check{display:none;}"
        ".copy-btn.copied{opacity:1;color:#34C759;}"
        ".copy-btn.copied .ic-copy{display:none;}"
        ".copy-btn.copied .ic-check{display:block;}"
        "</style></head><body>%@"
        "<script>"
        "function copyCode(btn){"
        "var pre=btn.parentElement.querySelector('pre');"
        "window.webkit.messageHandlers.copyCode.postMessage(pre.textContent);"
        "btn.classList.add('copied');btn.title='Copied';"
        "setTimeout(function(){btn.classList.remove('copied');btn.title='Copy';},1500);}"
        "function toggleTask(cb){"
        "window.webkit.messageHandlers.toggleTask.postMessage("
        "{line:parseInt(cb.getAttribute('data-line'),10),checked:cb.checked});}"
        "window.addEventListener('load',function(){window.scrollTo(0,%g);});"
        "</script>"
        "</body></html>",
        (double)_previewFontSize, fg, bg, headingColor,
        codeBg,
        borderColor,
        markBg,
        headingColor,
        codeBg,
        body,
        scrollY];

    [_previewWebView loadHTMLString:html baseURL:baseURL];
}

- (void)setPreviewFontSizeTo:(CGFloat)size {
    _previewFontSize = MIN(MAX(size, kPreviewFontSizeMin), kPreviewFontSizeMax);
    [[NSUserDefaults standardUserDefaults] setDouble:_previewFontSize forKey:kPreviewFontSizeKey];
    if (_editMode) return;
    NSString *js = [NSString stringWithFormat:@"document.body.style.fontSize='%gpx';",
                                              (double)_previewFontSize];
    [_previewWebView evaluateJavaScript:js completionHandler:nil];
}

- (IBAction)previewFontSizeUp:(id)sender    { [self setPreviewFontSizeTo:_previewFontSize + 1.0]; }
- (IBAction)previewFontSizeDown:(id)sender  { [self setPreviewFontSizeTo:_previewFontSize - 1.0]; }
- (IBAction)previewFontSizeReset:(id)sender { [self setPreviewFontSizeTo:kPreviewFontSizeDefault]; }

// ── WKNavigationDelegate ──────────────────────────────────

// The preview renders untrusted Markdown, so constrain where it can navigate:
// allow our own loadHTMLString render, hand real web links to the user's
// browser instead of hijacking the preview, and cancel everything else.
- (void)webView:(WKWebView *)webView
    decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
                    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    (void)webView;
    NSURL *url = navigationAction.request.URL;

    // The initial loadHTMLString render and in-page anchor jumps are "Other".
    if (navigationAction.navigationType == WKNavigationTypeOther) {
        decisionHandler(WKNavigationActionPolicyAllow);
        return;
    }

    NSString *scheme = url.scheme.lowercaseString;
    if ([scheme isEqualToString:@"http"]  ||
        [scheme isEqualToString:@"https"] ||
        [scheme isEqualToString:@"mailto"]) {
        [[NSWorkspace sharedWorkspace] openURL:url];
    }
    decisionHandler(WKNavigationActionPolicyCancel);
}

// ── WKScriptMessageHandler ────────────────────────────────

- (void)userContentController:(WKUserContentController *)userContentController
      didReceiveScriptMessage:(WKScriptMessage *)message {
    (void)userContentController;
    if ([message.name isEqualToString:@"copyCode"] &&
        [message.body isKindOfClass:[NSString class]]) {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        [pb clearContents];
        [pb setString:(NSString *)message.body forType:NSPasteboardTypeString];
    } else if ([message.name isEqualToString:@"toggleTask"] &&
               [message.body isKindOfClass:[NSDictionary class]]) {
        id line    = ((NSDictionary *)message.body)[@"line"];
        id checked = ((NSDictionary *)message.body)[@"checked"];
        if ([line isKindOfClass:[NSNumber class]] && [checked isKindOfClass:[NSNumber class]])
            [self setTaskAtLine:[line integerValue] checked:[checked boolValue]];
    }
}

// "- [ ] ", "* [x] ", "+ [X] " at the start of a line.
- (BOOL)isTaskLine:(NSString *)line {
    if (line.length < 6) return NO;
    unichar b = [line characterAtIndex:0], box = [line characterAtIndex:3];
    return (b == '-' || b == '*' || b == '+') &&
           [line characterAtIndex:1] == ' ' && [line characterAtIndex:2] == '[' &&
           (box == ' ' || box == 'x' || box == 'X') &&
           [line characterAtIndex:4] == ']' && [line characterAtIndex:5] == ' ';
}

// Ticks or clears a task box clicked in the preview. The line index comes from
// the page, so it is re-checked against the current text before anything is
// changed; on a mismatch the preview is re-rendered instead.
- (void)setTaskAtLine:(NSInteger)lineIndex checked:(BOOL)checked {
    if (_editMode || [self isRichTextMode] || lineIndex < 0) return;
    NSString *str = _textView.string;
    NSUInteger start = 0;
    for (NSInteger i = 0; i < lineIndex; i++) {
        NSRange nl = [str rangeOfString:@"\n" options:NSLiteralSearch
                                  range:NSMakeRange(start, str.length - start)];
        if (nl.location == NSNotFound) { [self updatePreview]; return; }
        start = NSMaxRange(nl);
    }
    NSRange nl = [str rangeOfString:@"\n" options:NSLiteralSearch
                              range:NSMakeRange(start, str.length - start)];
    NSUInteger end = (nl.location == NSNotFound) ? str.length : nl.location;
    NSString *line = [str substringWithRange:NSMakeRange(start, end - start)];
    if (![self isTaskLine:line]) { [self updatePreview]; return; }

    unichar cur = [line characterAtIndex:3];
    if ((cur == 'x' || cur == 'X') == checked) return;
    NSRange box = NSMakeRange(start + 3, 1);
    NSString *mark = checked ? @"x" : @" ";
    if (![_textView shouldChangeTextInRange:box replacementString:mark]) return;
    [_textView.textStorage replaceCharactersInRange:box withString:mark];
    [_textView didChangeText];   // marks the document edited, registers undo, re-renders
}

// ── Markdown → HTML ───────────────────────────────────────

- (NSString *)htmlEscape:(NSString *)str {
    NSMutableString *s = [str mutableCopy];
    [s replaceOccurrencesOfString:@"&"  withString:@"&amp;"  options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"<"  withString:@"&lt;"   options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@">"  withString:@"&gt;"   options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"\"" withString:@"&quot;" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"'"  withString:@"&#39;"  options:0 range:NSMakeRange(0, s.length)];
    return [s copy];
}

// Only allow URL schemes that are safe to open from the preview WKWebView.
// A denylist is not enough: WebKit strips control characters (tab, newline,
// CR) from inside a scheme at navigation time, so "java\tscript:…" would slip
// past a hasPrefix:@"javascript:" check and then execute. We compare against an
// allowlist after stripping control/whitespace from the scheme, and let
// relative paths (assets/…) and in-page anchors (#…) through untouched.
- (NSString *)sanitizeURL:(NSString *)url {
    NSString *trimmed = [url stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return @"#";
    if ([trimmed hasPrefix:@"#"]) return trimmed;             // in-page anchor

    NSRange colon = [trimmed rangeOfString:@":"];
    if (colon.location == NSNotFound) return trimmed;         // relative path

    // A '/' or '?' before the first ':' means the ':' is in a path/query, not a
    // scheme (e.g. "foo/bar:baz"); such URLs are relative and safe.
    NSRange slash = [trimmed rangeOfString:@"/"];
    NSRange query = [trimmed rangeOfString:@"?"];
    if ((slash.location != NSNotFound && slash.location < colon.location) ||
        (query.location != NSNotFound && query.location < colon.location))
        return trimmed;

    NSString *scheme = [trimmed substringToIndex:colon.location];
    scheme = [[scheme componentsSeparatedByCharactersInSet:
               [NSCharacterSet whitespaceAndNewlineCharacterSet]]
              componentsJoinedByString:@""];
    scheme = [[scheme componentsSeparatedByCharactersInSet:
               [NSCharacterSet controlCharacterSet]]
              componentsJoinedByString:@""];
    scheme = scheme.lowercaseString;

    static NSSet<NSString *> *allowed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ allowed = [NSSet setWithArray:@[@"http", @"https", @"mailto"]]; });
    return [allowed containsObject:scheme] ? trimmed : @"#";
}

// ── Emoji shortcodes ──────────────────────────────────────

// GitHub-style names (":joy:") for the common emoji. Unknown names return nil
// and are left as typed in the preview.
- (NSString *)emojiForShortcode:(NSString *)name {
    static NSDictionary<NSString *, NSString *> *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @{
            @"+1":@"👍", @"-1":@"👎", @"100":@"💯", @"1st_place_medal":@"🥇",
            @"2nd_place_medal":@"🥈", @"3rd_place_medal":@"🥉", @"airplane":@"✈️", @"alarm_clock":@"⏰",
            @"alien":@"👽", @"anchor":@"⚓", @"angel":@"👼", @"angry":@"😠",
            @"apple":@"🍎", @"arrow_down":@"⬇️", @"arrow_left":@"⬅️", @"arrow_right":@"➡️",
            @"arrow_right_hook":@"↪️", @"arrow_up":@"⬆️", @"arrows_counterclockwise":@"🔄", @"art":@"🎨",
            @"artist":@"🧑‍🎨", @"astonished":@"😲", @"astronaut":@"🧑‍🚀", @"au":@"🇦🇺",
            @"avocado":@"🥑", @"baby":@"👶", @"bacon":@"🥓", @"balloon":@"🎈",
            @"ballot_box_with_check":@"☑️", @"banana":@"🍌", @"bangbang":@"‼️", @"bar_chart":@"📊",
            @"baseball":@"⚾", @"basketball":@"🏀", @"battery":@"🔋", @"beach_umbrella":@"🏖️",
            @"bear":@"🐻", @"bee":@"🐝", @"beer":@"🍺", @"beers":@"🍻",
            @"bell":@"🔔", @"bicyclist":@"🚴", @"bike":@"🚲", @"bird":@"🐦",
            @"birthday":@"🎂", @"black_circle":@"⚫", @"black_heart":@"🖤", @"black_nib":@"✒️",
            @"blue_circle":@"🔵", @"blue_heart":@"💙", @"blush":@"😊", @"boat":@"⛵",
            @"book":@"📖", @"bookmark":@"🔖", @"books":@"📚", @"boom":@"💥",
            @"bouquet":@"💐", @"bow":@"🙇", @"bowling":@"🎳", @"boy":@"👦",
            @"br":@"🇧🇷", @"brain":@"🧠", @"bread":@"🍞", @"briefcase":@"💼",
            @"broken_heart":@"💔", @"bug":@"🐛", @"bulb":@"💡", @"burrito":@"🌯",
            @"bus":@"🚌", @"bust_in_silhouette":@"👤", @"busts_in_silhouette":@"👥", @"butterfly":@"🦋",
            @"ca":@"🇨🇦", @"cactus":@"🌵", @"cake":@"🍰", @"calendar":@"📆",
            @"call_me_hand":@"🤙", @"camera":@"📷", @"camera_flash":@"📸", @"candle":@"🕯️",
            @"candy":@"🍬", @"car":@"🚗", @"card_index_dividers":@"🗂️", @"carrot":@"🥕",
            @"cat":@"🐱", @"cd":@"💿", @"ch":@"🇨🇭", @"champagne":@"🍾",
            @"chart_with_downwards_trend":@"📉", @"chart_with_upwards_trend":@"📈", @"checkered_flag":@"🏁", @"cheese":@"🧀",
            @"cherries":@"🍒", @"cherry_blossom":@"🌸", @"chess_pawn":@"♟️", @"chicken":@"🐔",
            @"chocolate_bar":@"🍫", @"christmas_tree":@"🎄", @"clap":@"👏", @"clapper":@"🎬",
            @"clinking_glasses":@"🥂", @"clipboard":@"📋", @"cloud":@"☁️", @"clown_face":@"🤡",
            @"cn":@"🇨🇳", @"cocktail":@"🍸", @"coffee":@"☕", @"cold_sweat":@"😰",
            @"collision":@"💥", @"computer":@"💻", @"computer_mouse":@"🖱️", @"confetti_ball":@"🎊",
            @"confounded":@"😖", @"confused":@"😕", @"construction":@"🚧", @"construction_worker":@"👷",
            @"cook":@"🧑‍🍳", @"cookie":@"🍪", @"cool":@"🆒", @"cop":@"👮",
            @"copyright":@"©️", @"corn":@"🌽", @"cow":@"🐮", @"crab":@"🦀",
            @"credit_card":@"💳", @"crescent_moon":@"🌙", @"crossed_fingers":@"🤞", @"crown":@"👑",
            @"cry":@"😢", @"cupcake":@"🧁", @"dancer":@"💃", @"dark_sunglasses":@"🕶️",
            @"dart":@"🎯", @"date":@"📅", @"de":@"🇩🇪", @"deciduous_tree":@"🌳",
            @"desktop_computer":@"🖥️", @"detective":@"🕵️", @"disappointed":@"😞", @"dizzy":@"💫",
            @"dog":@"🐶", @"dollar":@"💵", @"dolphin":@"🐬", @"doughnut":@"🍩",
            @"dress":@"👗", @"droplet":@"💧", @"drum":@"🥁", @"dvd":@"📀",
            @"earth_africa":@"🌍", @"earth_americas":@"🌎", @"earth_asia":@"🌏", @"egg":@"🥚",
            @"eggplant":@"🍆", @"electric_plug":@"🔌", @"email":@"📧", @"envelope":@"✉️",
            @"es":@"🇪🇸", @"evergreen_tree":@"🌲", @"exclamation":@"❗", @"expressionless":@"😑",
            @"eye":@"👁️", @"eyeglasses":@"👓", @"eyes":@"👀", @"facepalm":@"🤦",
            @"facepunch":@"👊", @"fallen_leaf":@"🍂", @"family":@"👪", @"farmer":@"🧑‍🌾",
            @"fearful":@"😨", @"file_folder":@"📁", @"fire":@"🔥", @"firefighter":@"🧑‍🚒",
            @"fish":@"🐟", @"fist":@"✊", @"flashlight":@"🔦", @"floppy_disk":@"💾",
            @"flushed":@"😳", @"football":@"🏈", @"footprints":@"👣", @"four_leaf_clover":@"🍀",
            @"fox_face":@"🦊", @"fr":@"🇫🇷", @"free":@"🆓", @"fries":@"🍟",
            @"frog":@"🐸", @"fuelpump":@"⛽", @"game_die":@"🎲", @"gb":@"🇬🇧",
            @"gear":@"⚙️", @"gem":@"💎", @"ghost":@"👻", @"gift":@"🎁",
            @"girl":@"👧", @"globe_with_meridians":@"🌐", @"golf":@"⛳", @"grapes":@"🍇",
            @"green_apple":@"🍏", @"green_circle":@"🟢", @"green_heart":@"💚", @"grey_exclamation":@"❕",
            @"grey_question":@"❔", @"grimacing":@"😬", @"grin":@"😁", @"grinning":@"😀",
            @"guitar":@"🎸", @"hamburger":@"🍔", @"hammer":@"🔨", @"hammer_and_wrench":@"🛠️",
            @"hand":@"✋", @"handbag":@"👜", @"handshake":@"🤝", @"hankey":@"💩",
            @"headphones":@"🎧", @"hear_no_evil":@"🙉", @"heart":@"❤️", @"heart_eyes":@"😍",
            @"heavy_check_mark":@"✔️", @"heavy_exclamation_mark":@"❗", @"heavy_minus_sign":@"➖", @"heavy_multiplication_x":@"✖️",
            @"heavy_plus_sign":@"➕", @"helicopter":@"🚁", @"herb":@"🌿", @"hibiscus":@"🌺",
            @"high_heel":@"👠", @"honeybee":@"🐝", @"hospital":@"🏥", @"hot_pepper":@"🌶️",
            @"hotdog":@"🌭", @"hourglass":@"⌛", @"hourglass_flowing_sand":@"⏳", @"house":@"🏠",
            @"house_with_garden":@"🏡", @"hugs":@"🤗", @"ice_cream":@"🍨", @"icecream":@"🍦",
            @"ie":@"🇮🇪", @"in":@"🇮🇳", @"inbox_tray":@"📥", @"incoming_envelope":@"📨",
            @"infinity":@"♾️", @"information_desk_person":@"💁", @"information_source":@"ℹ️", @"innocent":@"😇",
            @"interrobang":@"⁉️", @"iphone":@"📱", @"it":@"🇮🇹", @"jeans":@"👖",
            @"jigsaw":@"🧩", @"joy":@"😂", @"jp":@"🇯🇵", @"judge":@"🧑‍⚖️",
            @"key":@"🔑", @"keyboard":@"⌨️", @"kiss":@"💋", @"kissing_heart":@"😘",
            @"kr":@"🇰🇷", @"label":@"🏷️", @"large_blue_diamond":@"🔷", @"large_orange_diamond":@"🔶",
            @"laughing":@"😆", @"ledger":@"📒", @"leftwards_arrow_with_hook":@"↩️", @"lemon":@"🍋",
            @"link":@"🔗", @"lion":@"🦁", @"lipstick":@"💄", @"lock":@"🔒",
            @"loudspeaker":@"📢", @"mag":@"🔍", @"mag_right":@"🔎", @"magnet":@"🧲",
            @"mailbox":@"📫", @"man":@"👨", @"man_shrugging":@"🤷‍♂️", @"maple_leaf":@"🍁",
            @"mask":@"😷", @"medal_sports":@"🏅", @"mega":@"📣", @"memo":@"📝",
            @"metal":@"🤘", @"microphone":@"🎤", @"microscope":@"🔬", @"middle_finger":@"🖕",
            @"milk_glass":@"🥛", @"money_mouth_face":@"🤑", @"moneybag":@"💰", @"monkey_face":@"🐵",
            @"mortar_board":@"🎓", @"motorcycle":@"🏍️", @"mountain":@"⛰️", @"mouse":@"🐭",
            @"movie_camera":@"🎥", @"muscle":@"💪", @"mushroom":@"🍄", @"musical_note":@"🎵",
            @"mx":@"🇲🇽", @"negative_squared_cross_mark":@"❎", @"nerd_face":@"🤓", @"neutral_face":@"😐",
            @"new":@"🆕", @"newspaper":@"📰", @"ninja":@"🥷", @"nl":@"🇳🇱",
            @"no_bell":@"🔕", @"no_entry":@"⛔", @"no_entry_sign":@"🚫", @"no_good":@"🙅",
            @"no_mouth":@"😶", @"notebook":@"📓", @"notes":@"🎶", @"nut_and_bolt":@"🔩",
            @"ocean":@"🌊", @"octopus":@"🐙", @"office":@"🏢", @"ok":@"🆗",
            @"ok_hand":@"👌", @"ok_woman":@"🙆", @"old_key":@"🗝️", @"older_man":@"👴",
            @"older_woman":@"👵", @"open_book":@"📖", @"open_file_folder":@"📂", @"open_hands":@"👐",
            @"open_mouth":@"😮", @"orange_circle":@"🟠", @"orange_heart":@"🧡", @"outbox_tray":@"📤",
            @"package":@"📦", @"page_facing_up":@"📄", @"palm_tree":@"🌴", @"panda_face":@"🐼",
            @"paperclip":@"📎", @"partly_sunny":@"⛅", @"partying_face":@"🥳", @"peach":@"🍑",
            @"pen":@"🖊️", @"pencil":@"📝", @"pencil2":@"✏️", @"penguin":@"🐧",
            @"pensive":@"😔", @"persevere":@"😣", @"person_facepalming":@"🤦", @"person_shrugging":@"🤷",
            @"phone":@"☎️", @"piano":@"🎹", @"pig":@"🐷", @"pill":@"💊",
            @"pilot":@"🧑‍✈️", @"pinched_fingers":@"🤌", @"pineapple":@"🍍", @"pirate_flag":@"🏴‍☠️",
            @"pizza":@"🍕", @"pleading_face":@"🥺", @"point_down":@"👇", @"point_left":@"👈",
            @"point_right":@"👉", @"point_up":@"☝️", @"point_up_2":@"👆", @"poop":@"💩",
            @"popcorn":@"🍿", @"pray":@"🙏", @"printer":@"🖨️", @"punch":@"👊",
            @"purple_circle":@"🟣", @"purple_heart":@"💜", @"pushpin":@"📌", @"question":@"❓",
            @"rabbit":@"🐰", @"radio":@"📻", @"rage":@"😡", @"rainbow":@"🌈",
            @"rainbow_flag":@"🏳️‍🌈", @"raised_eyebrow":@"🤨", @"raised_hand":@"✋", @"raised_hands":@"🙌",
            @"raising_hand":@"🙋", @"ramen":@"🍜", @"recycle":@"♻️", @"red_car":@"🚗",
            @"red_circle":@"🔴", @"registered":@"®️", @"relieved":@"😌", @"ribbon":@"🎀",
            @"ring":@"💍", @"robot":@"🤖", @"rocket":@"🚀", @"rofl":@"🤣",
            @"roll_eyes":@"🙄", @"rose":@"🌹", @"round_pushpin":@"📍", @"runner":@"🏃",
            @"running":@"🏃", @"running_shoe":@"👟", @"sailboat":@"⛵", @"santa":@"🎅",
            @"satisfied":@"😆", @"school":@"🏫", @"school_satchel":@"🎒", @"scientist":@"🧑‍🔬",
            @"scissors":@"✂️", @"scream":@"😱", @"se":@"🇸🇪", @"see_no_evil":@"🙈",
            @"seedling":@"🌱", @"shark":@"🦈", @"shield":@"🛡️", @"ship":@"🚢",
            @"shrug":@"🤷", @"shushing_face":@"🤫", @"skull":@"💀", @"sleeping":@"😴",
            @"sleepy":@"😪", @"slightly_frowning_face":@"🙁", @"slightly_smiling_face":@"🙂", @"small_red_triangle":@"🔺",
            @"smile":@"😄", @"smiley":@"😃", @"smirk":@"😏", @"snail":@"🐌",
            @"snake":@"🐍", @"snowflake":@"❄️", @"snowman":@"⛄", @"sob":@"😭",
            @"soccer":@"⚽", @"sos":@"🆘", @"spaghetti":@"🍝", @"sparkles":@"✨",
            @"sparkling_heart":@"💖", @"speak_no_evil":@"🙊", @"speech_balloon":@"💬", @"spiral_calendar":@"🗓️",
            @"star":@"⭐", @"star2":@"🌟", @"star_struck":@"🤩", @"statue_of_liberty":@"🗽",
            @"stop_sign":@"🛑", @"stopwatch":@"⏱️", @"strawberry":@"🍓", @"stuck_out_tongue":@"😛",
            @"stuck_out_tongue_winking_eye":@"😜", @"sun_with_face":@"🌞", @"sunflower":@"🌻", @"sunglasses":@"😎",
            @"sunny":@"☀️", @"surfer":@"🏄", @"sushi":@"🍣", @"sweat":@"😓",
            @"sweat_drops":@"💦", @"sweat_smile":@"😅", @"swimmer":@"🏊", @"syringe":@"💉",
            @"taco":@"🌮", @"tada":@"🎉", @"taxi":@"🚕", @"tea":@"🍵",
            @"teacher":@"🧑‍🏫", @"technologist":@"🧑‍💻", @"telephone":@"☎️", @"telescope":@"🔭",
            @"tennis":@"🎾", @"tent":@"⛺", @"test_tube":@"🧪", @"thinking":@"🤔",
            @"thought_balloon":@"💭", @"thumbsdown":@"👎", @"thumbsup":@"👍", @"tiger":@"🐯",
            @"tired_face":@"😫", @"tm":@"™️", @"tomato":@"🍅", @"tophat":@"🎩",
            @"train":@"🚆", @"triangular_flag_on_post":@"🚩", @"triumph":@"😤", @"trophy":@"🏆",
            @"tropical_drink":@"🍹", @"truck":@"🚚", @"tshirt":@"👕", @"tulip":@"🌷",
            @"turtle":@"🐢", @"tv":@"📺", @"two_hearts":@"💕", @"uk":@"🇬🇧",
            @"umbrella":@"☔", @"umbrella_closed":@"🌂", @"unamused":@"😒", @"unicorn":@"🦄",
            @"unlock":@"🔓", @"up":@"🆙", @"upside_down_face":@"🙃", @"us":@"🇺🇸",
            @"v":@"✌️", @"video_game":@"🎮", @"volleyball":@"🏐", @"walking":@"🚶",
            @"warning":@"⚠️", @"wastebasket":@"🗑️", @"watch":@"⌚", @"watermelon":@"🍉",
            @"wave":@"👋", @"weary":@"😩", @"weight_lifting":@"🏋️", @"whale":@"🐳",
            @"white_check_mark":@"✅", @"white_circle":@"⚪", @"white_flag":@"🏳️", @"white_heart":@"🤍",
            @"wine_glass":@"🍷", @"wink":@"😉", @"woman":@"👩", @"woman_shrugging":@"🤷‍♀️",
            @"worried":@"😟", @"wrench":@"🔧", @"writing_hand":@"✍️", @"x":@"❌",
            @"yawning_face":@"🥱", @"yellow_circle":@"🟡", @"yellow_heart":@"💛", @"yum":@"😋",
            @"zany_face":@"🤪", @"zap":@"⚡", @"zipper_mouth_face":@"🤐", @"zzz":@"💤",
        };
    });
    return table[name];
}

- (NSString *)applyInlineMarkdown:(NSString *)text {
    __block NSMutableString *s = [[self htmlEscape:text] mutableCopy];

    NSMutableString *(^sub)(NSString *, NSString *) = ^(NSString *pat, NSString *tpl) {
        NSRegularExpression *rx = [NSRegularExpression
            regularExpressionWithPattern:pat options:0 error:nil];
        return [[rx stringByReplacingMatchesInString:s
                                             options:0
                                               range:NSMakeRange(0, s.length)
                                        withTemplate:tpl] mutableCopy];
    };

    // Like `sub`, but the replacement for each match is produced by a block so
    // we can sanitize captured URLs instead of trusting them verbatim.
    NSMutableString *(^subBlock)(NSString *, NSString *(^)(NSTextCheckingResult *)) =
    ^(NSString *pat, NSString *(^build)(NSTextCheckingResult *m)) {
        NSRegularExpression *rx = [NSRegularExpression
            regularExpressionWithPattern:pat options:0 error:nil];
        NSMutableString *buf = [NSMutableString string];
        __block NSUInteger last = 0;
        [rx enumerateMatchesInString:s options:0 range:NSMakeRange(0, s.length)
                          usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop){
            (void)f; (void)stop;
            [buf appendString:[s substringWithRange:NSMakeRange(last, m.range.location - last)]];
            [buf appendString:build(m)];
            last = NSMaxRange(m.range);
        }];
        [buf appendString:[s substringFromIndex:last]];
        return buf;
    };

    NSMutableArray<NSString *> *slots = [NSMutableArray array];
    {
        NSRegularExpression *rx = [NSRegularExpression
            regularExpressionWithPattern:@"`([^`\n]+)`" options:0 error:nil];
        NSMutableString *buf = [NSMutableString string];
        __block NSUInteger last = 0;
        [rx enumerateMatchesInString:s options:0 range:NSMakeRange(0, s.length)
                          usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop){
            (void)f; (void)stop;
            [buf appendString:[s substringWithRange:NSMakeRange(last, m.range.location - last)]];
            NSString *inner = [s substringWithRange:[m rangeAtIndex:1]];
            [buf appendFormat:@"\x02%lu\x03", (unsigned long)slots.count];
            [slots addObject:[NSString stringWithFormat:@"<code>%@</code>", inner]];
            last = NSMaxRange(m.range);
        }];
        [buf appendString:[s substringFromIndex:last]];
        [s setString:buf];
    }

    // Park link and image targets so the inline rules below can't rewrite
    // characters inside URLs (e.g. "_" or "~").
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    s = subBlock(@"\\]\\(([^\\)]+)\\)", ^NSString *(NSTextCheckingResult *m){
        [urls addObject:[s substringWithRange:[m rangeAtIndex:1]]];
        return [NSString stringWithFormat:@"](\x04%lu\x05)", (unsigned long)(urls.count - 1)];
    });
    NSString *(^urlFor)(NSString *) = ^NSString *(NSString *token) {
        if (token.length > 2 && [token characterAtIndex:0] == 0x04) {
            NSUInteger idx = (NSUInteger)[[token substringWithRange:
                                           NSMakeRange(1, token.length - 2)] integerValue];
            if (idx < urls.count) return urls[idx];
        }
        return token;
    };

    // Emoji shortcodes such as :joy: (unknown names are left as typed).
    // Runs before the "_" italic rule so :white_check_mark: stays intact.
    s = subBlock(@":([a-z0-9_+\\-]+):", ^NSString *(NSTextCheckingResult *m){
        NSString *emoji = [self emojiForShortcode:[s substringWithRange:[m rangeAtIndex:1]]];
        return emoji ?: [s substringWithRange:m.range];
    });

    s = sub(@"\\*{3}(.+?)\\*{3}",                     @"<strong><em>$1</em></strong>");
    s = sub(@"\\*{2}(.+?)\\*{2}",                     @"<strong>$1</strong>");
    s = sub(@"__(.+?)__",                              @"<strong>$1</strong>");
    s = sub(@"(?<!\\*)\\*([^\\*\n]+)\\*(?!\\*)",       @"<em>$1</em>");
    s = sub(@"(?<!_)_([^_\n]+)_(?!_)",                 @"<em>$1</em>");
    s = sub(@"~~(.+?)~~",                              @"<del>$1</del>");
    // Extended syntax: ==highlight==, H~2~O, X^2^ (no spaces inside sub/sup)
    s = sub(@"==(?=\\S)(.+?)(?<=\\S)==",            @"<mark>$1</mark>");
    s = sub(@"(?<!~)~([^~\\s]+)~(?!~)",               @"<sub>$1</sub>");
    s = sub(@"\\^([^\\^\\s]+)\\^",                  @"<sup>$1</sup>");
    s = subBlock(@"!\\[([^\\]]*)\\]\\(([^\\)]+)\\)", ^NSString *(NSTextCheckingResult *m){
        NSString *alt = [s substringWithRange:[m rangeAtIndex:1]];
        NSString *url = [self sanitizeURL:urlFor([s substringWithRange:[m rangeAtIndex:2]])];
        return [NSString stringWithFormat:@"<img alt=\"%@\" src=\"%@\">", alt, url];
    });
    s = subBlock(@"\\[([^\\]]+)\\]\\(([^\\)]+)\\)", ^NSString *(NSTextCheckingResult *m){
        NSString *label = [s substringWithRange:[m rangeAtIndex:1]];
        NSString *url   = [self sanitizeURL:urlFor([s substringWithRange:[m rangeAtIndex:2]])];
        return [NSString stringWithFormat:@"<a href=\"%@\">%@</a>", url, label];
    });
    // Targets that weren't part of a link go back as typed.
    s = subBlock(@"\x04[0-9]+\x05", ^NSString *(NSTextCheckingResult *m){
        return urlFor([s substringWithRange:m.range]);
    });

    for (NSUInteger i = 0; i < slots.count; i++) {
        NSString *key = [NSString stringWithFormat:@"\x02%lu\x03", (unsigned long)i];
        [s replaceOccurrencesOfString:key withString:slots[i]
                              options:0 range:NSMakeRange(0, s.length)];
    }

    return [s copy];
}

// ── YAML Front Matter ─────────────────────────────────────
// A leading `---` on line 1, any lines, then a closing `---` or `...`. Only
// recognized when a closing fence exists, so a lone `---` stays a thematic
// break (CommonMark). Returns the number of leading lines the block spans, or
// 0 if there is none.
- (NSUInteger)frontMatterLineCount:(NSArray<NSString *> *)lines {
    if (lines.count < 2) return 0;
    NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];
    if (![[lines[0] stringByTrimmingCharactersInSet:ws] isEqualToString:@"---"])
        return 0;
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *t = [lines[i] stringByTrimmingCharactersInSet:ws];
        if ([t isEqualToString:@"---"] || [t isEqualToString:@"..."]) return i + 1;
    }
    return 0;   // no closing fence → not front matter
}

// The `title:` value from a front-matter block (quotes stripped), or nil.
- (NSString *)frontMatterTitle:(NSArray<NSString *> *)lines count:(NSUInteger)count {
    NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];
    for (NSUInteger i = 1; i + 1 < count; i++) {   // between the two fences
        NSRange colon = [lines[i] rangeOfString:@":"];
        if (colon.location == NSNotFound) continue;
        NSString *key = [[lines[i] substringToIndex:colon.location] stringByTrimmingCharactersInSet:ws];
        if (![key.lowercaseString isEqualToString:@"title"]) continue;
        NSString *val = [[lines[i] substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:ws];
        if (val.length >= 2 &&
            ([val hasPrefix:@"\""] || [val hasPrefix:@"'"]) &&
            [val hasSuffix:[val substringToIndex:1]])
            val = [val substringWithRange:NSMakeRange(1, val.length - 2)];
        return val.length ? val : nil;
    }
    return nil;
}

// Block-level HTML tags whose presence at the start of a line begins a raw
// HTML passthrough region (CommonMark-style, ending at the next blank line).
// Only formatting tags are listed; <script>, <iframe> &c. are deliberately
// absent, so a line like "<script>…" is escaped as text rather than rendered.
+ (NSSet<NSString *> *)allowedHTMLTags {
    static NSSet<NSString *> *tags;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tags = [NSSet setWithArray:@[
            @"div", @"span", @"p", @"br", @"hr",
            @"h1", @"h2", @"h3", @"h4", @"h5", @"h6",
            @"b", @"strong", @"i", @"em", @"u", @"s", @"strike", @"del", @"ins",
            @"mark", @"sub", @"sup", @"small", @"big", @"center", @"font",
            @"a", @"img", @"picture", @"source", @"figure", @"figcaption",
            @"ul", @"ol", @"li", @"dl", @"dt", @"dd",
            @"table", @"thead", @"tbody", @"tfoot", @"tr", @"td", @"th",
            @"caption", @"colgroup", @"col",
            @"blockquote", @"pre", @"code", @"kbd", @"samp", @"var",
            @"abbr", @"cite", @"q", @"time", @"wbr", @"details", @"summary",
            @"section", @"article", @"header", @"footer", @"nav", @"aside",
            @"main", @"address",
        ]];
    });
    return tags;
}

// The tag name a "<"-led line opens with, lowercased, or nil if the line does
// not begin with a recognisable HTML tag.
- (NSString *)leadingHTMLTagName:(NSString *)trimmed {
    if (trimmed.length < 2 || [trimmed characterAtIndex:0] != '<') return nil;
    NSUInteger k = 1;
    if (k < trimmed.length && [trimmed characterAtIndex:k] == '/') k++;
    NSUInteger start = k;
    while (k < trimmed.length) {
        unichar c = [trimmed characterAtIndex:k];
        BOOL nameChar = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                        (c >= '0' && c <= '9');
        if (!nameChar) break;
        k++;
    }
    if (k == start) return nil;
    return [[trimmed substringWithRange:NSMakeRange(start, k - start)] lowercaseString];
}

- (BOOL)lineStartsHTMLBlock:(NSString *)trimmed {
    NSString *name = [self leadingHTMLTagName:trimmed];
    return name && [[[self class] allowedHTMLTags] containsObject:name];
}

// Clean one "<…>" tag: drop it entirely unless its name is allow-listed; strip
// on*="…" event handlers and neutralise javascript:/vbscript: URLs on the rest.
- (NSString *)sanitizeHTMLTag:(NSString *)tag {
    if (tag.length < 3) return @"";
    NSString *inner = [[tag substringWithRange:NSMakeRange(1, tag.length - 2)]
                       stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    BOOL closing = [inner hasPrefix:@"/"];
    NSString *afterSlash = closing ? [[inner substringFromIndex:1]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] : inner;
    BOOL selfClose = [afterSlash hasSuffix:@"/"];
    NSUInteger k = 0;
    while (k < afterSlash.length) {
        unichar c = [afterSlash characterAtIndex:k];
        BOOL nameChar = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                        (c >= '0' && c <= '9');
        if (!nameChar) break;
        k++;
    }
    NSString *name = [[afterSlash substringToIndex:k] lowercaseString];
    if (!name.length || ![[[self class] allowedHTMLTags] containsObject:name]) return @"";
    if (closing) return [NSString stringWithFormat:@"</%@>", name];

    NSMutableString *attrs = [[afterSlash substringFromIndex:k] mutableCopy];
    if (selfClose && attrs.length)
        [attrs deleteCharactersInRange:NSMakeRange(attrs.length - 1, 1)];
    // Strip event handlers (onload=, onclick=, …) in any quoting style.
    NSRegularExpression *onRe = [NSRegularExpression regularExpressionWithPattern:
        @"\\son[a-z]+\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s>]+)"
        options:NSRegularExpressionCaseInsensitive error:nil];
    [onRe replaceMatchesInString:attrs options:0 range:NSMakeRange(0, attrs.length) withTemplate:@""];
    // Neutralise javascript:/vbscript: in URL-bearing attributes.
    NSRegularExpression *jsRe = [NSRegularExpression regularExpressionWithPattern:
        @"(href|src|xlink:href|action|formaction)\\s*=\\s*"
        @"(\"\\s*(javascript|vbscript):[^\"]*\"|'\\s*(javascript|vbscript):[^']*'"
        @"|(javascript|vbscript):[^\\s>]+)"
        options:NSRegularExpressionCaseInsensitive error:nil];
    [jsRe replaceMatchesInString:attrs options:0 range:NSMakeRange(0, attrs.length) withTemplate:@"$1=\"#\""];
    return [NSString stringWithFormat:@"<%@%@%@>", name, attrs, selfClose ? @" /" : @""];
}

// Sanitise a raw HTML region: remove script/style-type elements with their
// contents, then keep only allow-listed, cleaned tags. Text between tags is
// left untouched (the user's own content).
- (NSString *)sanitizeHTMLBlock:(NSString *)html {
    NSMutableString *s = [html mutableCopy];
    for (NSString *tag in @[@"script", @"style", @"iframe", @"object", @"embed",
                            @"form", @"template", @"noscript", @"svg", @"math"]) {
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:
            [NSString stringWithFormat:@"<%@\\b[\\s\\S]*?</%@\\s*>", tag, tag]
            options:NSRegularExpressionCaseInsensitive error:nil];
        [re replaceMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@""];
    }
    NSRegularExpression *tagRe = [NSRegularExpression regularExpressionWithPattern:@"<[^>]+>"
                                                                          options:0 error:nil];
    NSMutableString *out = [NSMutableString string];
    __block NSUInteger last = 0;
    [tagRe enumerateMatchesInString:s options:0 range:NSMakeRange(0, s.length)
                         usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
        (void)flags; (void)stop;
        NSRange r = m.range;
        if (r.location > last)
            [out appendString:[s substringWithRange:NSMakeRange(last, r.location - last)]];
        [out appendString:[self sanitizeHTMLTag:[s substringWithRange:r]]];
        last = r.location + r.length;
    }];
    if (last < s.length) [out appendString:[s substringFromIndex:last]];
    return [out copy];
}

- (NSString *)markdownToHTML:(NSString *)rawMD {
    BOOL dark = [self isDarkMode];
    NSString *codeBg     = dark ? @"#242424" : @"#E8E6E3";
    NSString *tableBdr   = dark ? @"#444444" : @"#C8C6C3";
    NSString *borderColor= dark ? @"#444444" : @"#C8C6C3";

    NSMutableString *out = [NSMutableString string];
    NSArray<NSString *> *lines = [rawMD componentsSeparatedByString:@"\n"];
    NSUInteger n = lines.count;

    // Skip a leading YAML front-matter block; it is metadata, not body. The
    // loop still indexes real document lines, so task-list data-line values
    // stay correct.
    NSUInteger fmCount = [self frontMatterLineCount:lines];

    __block BOOL inFence  = NO;
    __block BOOL inOL     = NO;
    __block NSUInteger olCounter = 0;
    __block NSMutableString *para = [NSMutableString string];
    __block NSMutableString *paraRaw = [NSMutableString string];   // same lines, "\n"-joined

    // Opening of a code block with its copy icon; close with "</pre></div>".
    NSString *codeBlockOpen = [NSString stringWithFormat:
        @"<div class='code-block'>"
        "<button class='copy-btn' onclick='copyCode(this)' title='Copy' aria-label='Copy code'>"
        "<svg class='ic-copy' viewBox='0 0 16 16' width='15' height='15' fill='none'"
        " stroke='currentColor' stroke-width='1.4' stroke-linejoin='round'>"
        "<rect x='5.5' y='5.5' width='8' height='8' rx='1.5'/>"
        "<path d='M10.5 3.5v-.5a1 1 0 0 0-1-1h-6a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h.5'/></svg>"
        "<svg class='ic-check' viewBox='0 0 16 16' width='15' height='15' fill='none'"
        " stroke='currentColor' stroke-width='1.8' stroke-linecap='round' stroke-linejoin='round'>"
        "<path d='M3.5 8.5l3 3 6-7'/></svg>"
        "</button>"
        "<pre class='code-pre' style='background:%@;'>",
        codeBg];

    void (^flushPara)(void) = ^{
        if (!para.length) return;
        // A paragraph that is one `code span` and nothing else is shown as a
        // code block with a copy icon, keeping its line breaks for copying.
        NSString *raw = [paraRaw stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceCharacterSet]];
        if (raw.length > 2 && [raw hasPrefix:@"`"] && [raw hasSuffix:@"`"]) {
            NSString *inner = [raw substringWithRange:NSMakeRange(1, raw.length - 2)];
            if ([inner rangeOfString:@"`"].location == NSNotFound &&
                [inner stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceAndNewlineCharacterSet]].length) {
                [out appendFormat:@"%@%@</pre></div>\n", codeBlockOpen, [self htmlEscape:inner]];
                [para setString:@""];
                [paraRaw setString:@""];
                return;
            }
        }
        [out appendFormat:@"<p>%@</p>\n", [self applyInlineMarkdown:[para copy]]];
        [para setString:@""];
        [paraRaw setString:@""];
    };
    void (^closeLists)(void) = ^{
        if (inOL) { inOL = NO; olCounter = 0; }
    };

    for (NSUInteger i = fmCount; i < n; i++) {
        NSString *line = lines[i];

        if (inFence) {
            if ([line hasPrefix:@"```"] || [line hasPrefix:@"~~~"]) {
                [out appendString:@"</pre></div>\n"];
                inFence = NO;
            } else {
                [out appendString:[self htmlEscape:line]];
                [out appendString:@"\n"];
            }
            continue;
        }

        if ([line hasPrefix:@"```"] || [line hasPrefix:@"~~~"]) {
            flushPara(); closeLists();
            [out appendString:codeBlockOpen];
            inFence = YES;
            continue;
        }

        NSString *trimmed = [line stringByTrimmingCharactersInSet:
                             [NSCharacterSet whitespaceCharacterSet]];
        if (!trimmed.length) {
            flushPara(); closeLists();
            continue;
        }

        // Raw HTML block: a line opening with an allow-listed tag starts a
        // passthrough region that runs until the next blank line. The region is
        // sanitised (scripts/handlers/unknown tags removed) before rendering.
        if ([self lineStartsHTMLBlock:trimmed]) {
            flushPara(); closeLists();
            NSMutableString *rawHTML = [NSMutableString string];
            while (i < n) {
                NSString *l = lines[i];
                if (![[l stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceCharacterSet]] length]) break;
                if (rawHTML.length) [rawHTML appendString:@"\n"];
                [rawHTML appendString:l];
                i++;
            }
            i--;   // outer loop re-increments; a blank line is handled next pass
            [out appendString:[self sanitizeHTMLBlock:rawHTML]];
            [out appendString:@"\n"];
            continue;
        }

        // ATX headers
        {
            NSUInteger h = 0;
            while (h < 6 && h < line.length && [line characterAtIndex:h] == '#') h++;
            if (h > 0 && h < line.length && [line characterAtIndex:h] == ' ') {
                flushPara(); closeLists();
                NSString *text = [[line substringFromIndex:h + 1]
                    stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                [out appendFormat:@"<h%lu>%@</h%lu>\n",
                    (unsigned long)h, [self applyInlineMarkdown:text], (unsigned long)h];
                continue;
            }
        }

        // Setext headers
        if (i + 1 < n && !para.length) {
            NSString *next = [lines[i + 1] stringByTrimmingCharactersInSet:
                              [NSCharacterSet whitespaceCharacterSet]];
            if (next.length >= 2) {
                BOOL allEq = YES, allDash = YES;
                for (NSUInteger j = 0; j < next.length; j++) {
                    unichar c = [next characterAtIndex:j];
                    if (c != '=') allEq   = NO;
                    if (c != '-') allDash = NO;
                }
                if (allEq) {
                    flushPara(); closeLists();
                    [out appendFormat:@"<h1>%@</h1>\n", [self applyInlineMarkdown:line]];
                    i++; continue;
                }
                if (allDash) {
                    flushPara(); closeLists();
                    [out appendFormat:@"<h2>%@</h2>\n", [self applyInlineMarkdown:line]];
                    i++; continue;
                }
            }
        }

        // Horizontal rule
        {
            NSString *t = [trimmed stringByReplacingOccurrencesOfString:@" " withString:@""];
            if (t.length >= 3) {
                unichar fc = [t characterAtIndex:0];
                if (fc == '-' || fc == '*' || fc == '_') {
                    BOOL hr = YES;
                    for (NSUInteger j = 0; j < t.length; j++)
                        if ([t characterAtIndex:j] != fc) { hr = NO; break; }
                    if (hr) {
                        flushPara(); closeLists();
                        [out appendString:@"<hr>\n"];
                        continue;
                    }
                }
            }
        }

        // Blockquote
        if ([line hasPrefix:@"> "]) {
            flushPara(); closeLists();
            [out appendFormat:
                @"<table width='100%%' cellpadding='0' cellspacing='0' border='0'"
                " style='margin:.6em 0;'><tr>"
                "<td bgcolor='%@' style='width:3px;'>&nbsp;&nbsp;</td>"
                "<td style='padding:2px 0 2px 12px;'>%@</td>"
                "</tr></table>\n",
                borderColor,
                [self applyInlineMarkdown:[line substringFromIndex:2]]];
            continue;
        }

        // GFM table
        if ([trimmed hasPrefix:@"|"] && i + 1 < n) {
            NSString *nextTrimmed = [[lines[i + 1] stringByTrimmingCharactersInSet:
                                      [NSCharacterSet whitespaceCharacterSet]]
                                     stringByReplacingOccurrencesOfString:@" " withString:@""];
            BOOL isSep = nextTrimmed.length > 0;
            for (NSUInteger k = 0; k < nextTrimmed.length && isSep; k++) {
                unichar c = [nextTrimmed characterAtIndex:k];
                if (c != '|' && c != '-' && c != ':') isSep = NO;
            }
            if (isSep) {
                flushPara(); closeLists();
                NSArray<NSString *> *hCells = [trimmed componentsSeparatedByString:@"|"];
                [out appendFormat:
                    @"<table cellpadding='6' cellspacing='0' border='1'"
                    " bordercolor='%@' style='border-collapse:collapse;margin:1em 0;'>",
                    tableBdr];
                [out appendString:@"<tr>"];
                for (NSString *cell in hCells) {
                    NSString *ct = [cell stringByTrimmingCharactersInSet:
                                    [NSCharacterSet whitespaceCharacterSet]];
                    if (!ct.length) continue;
                    [out appendFormat:@"<th style='padding:6px 12px;"
                        "text-align:left;border:1px solid %@;font-weight:600;'>%@</th>",
                        tableBdr, [self applyInlineMarkdown:ct]];
                }
                [out appendString:@"</tr>\n"];
                i += 2;
                while (i < n) {
                    NSString *row = [lines[i] stringByTrimmingCharactersInSet:
                                     [NSCharacterSet whitespaceCharacterSet]];
                    if (!row.length || ![row hasPrefix:@"|"]) break;
                    NSArray<NSString *> *cells = [row componentsSeparatedByString:@"|"];
                    [out appendString:@"<tr>"];
                    for (NSString *cell in cells) {
                        NSString *ct = [cell stringByTrimmingCharactersInSet:
                                        [NSCharacterSet whitespaceCharacterSet]];
                        if (!ct.length) continue;
                        [out appendFormat:@"<td style='padding:6px 12px;"
                            "border:1px solid %@;'>%@</td>",
                            tableBdr, [self applyInlineMarkdown:ct]];
                    }
                    [out appendString:@"</tr>\n"];
                    i++;
                }
                [out appendString:@"</table>\n"];
                i--;
                continue;
            }
        }

        // GFM task list
        // data-line is the source line index, so a click can update the Markdown.
        if ([self isTaskLine:line]) {
            flushPara();
            if (inOL) { inOL = NO; olCounter = 0; }
            BOOL checked = [line characterAtIndex:3] != ' ';
            [out appendFormat:@"<div class='task'><input type='checkbox' data-line='%lu'%@"
                               " onchange='toggleTask(this)'><span>%@</span></div>\n",
                (unsigned long)i, checked ? @" checked" : @"",
                [self applyInlineMarkdown:[line substringFromIndex:6]]];
            continue;
        }

        // Unordered list
        if (line.length >= 2 &&
            ([line hasPrefix:@"- "] || [line hasPrefix:@"* "] || [line hasPrefix:@"+ "])) {
            flushPara();
            if (inOL) { inOL = NO; olCounter = 0; }
            [out appendFormat:@"<p style='margin:0 0 .15em 20px;'>&#x2013;&nbsp;%@</p>\n",
                [self applyInlineMarkdown:[line substringFromIndex:2]]];
            continue;
        }

        // Ordered list
        {
            NSRange dot = [line rangeOfString:@". "];
            if (dot.location != NSNotFound && dot.location > 0 && dot.location <= 9) {
                NSString *num = [line substringToIndex:dot.location];
                BOOL allDigits = YES;
                for (NSUInteger j = 0; j < num.length; j++) {
                    unichar c = [num characterAtIndex:j];
                    if (c < '0' || c > '9') { allDigits = NO; break; }
                }
                if (allDigits) {
                    flushPara();
                    if (!inOL) { inOL = YES; olCounter = 0; }
                    olCounter++;
                    [out appendFormat:@"<p style='margin:0 0 .15em 20px;'>%lu.&nbsp;%@</p>\n",
                        (unsigned long)olCounter,
                        [self applyInlineMarkdown:[line substringFromIndex:dot.location + 2]]];
                    continue;
                }
            }
        }

        // Paragraph
        closeLists();
        if (para.length) { [para appendString:@" "]; [paraRaw appendString:@"\n"]; }
        [para appendString:line];
        [paraRaw appendString:line];
    }

    flushPara();
    if (inFence) [out appendString:@"</pre></div>\n"];
    return [out copy];
}

// ── WYSIWYM Markdown Formatting ───────────────────────────

- (void)applyWYSIWYMFormatting {
    if ([self isRichTextMode]) return;
    NSTextStorage *ts  = _textView.textStorage;
    NSString      *str = [ts.string copy];
    NSUInteger     len = str.length;
    if (!len) return;

    NSRange    cursorRange = _textView.selectedRange;
    NSUInteger cursorLoc   = (cursorRange.location != NSNotFound) ? cursorRange.location : NSUIntegerMax;

    _isHighlighting = YES;
    [ts beginEditing];

    NSColor *baseFg     = [self iaTextColor];
    NSColor *bgColor    = [self iaBgColor];
    NSFont  *baseFont   = [self currentFont];
    NSColor *headColor  = [self iaHeadingColor];
    NSColor *codeColor  = [self iaCodeColor];
    NSColor *dimColor   = [NSColor secondaryLabelColor];
    NSColor *quoteColor = [NSColor secondaryLabelColor];
    // Hidden markers get a near-zero-width font as well as the background
    // colour, so **bold** reads as "bold" without gaps where the ** were.
    NSFont  *hiddenFont = [NSFont systemFontOfSize:0.1];

    NSFontManager *fm      = [NSFontManager sharedFontManager];
    NSFont *boldFont       = [fm convertFont:baseFont toHaveTrait:NSBoldFontMask];
    NSFont *italicFont     = [fm convertFont:baseFont toHaveTrait:NSItalicFontMask];
    NSFont *boldItalicFont = [fm convertFont:boldFont toHaveTrait:NSItalicFontMask];
    NSFont *monoFont       = [NSFont monospacedSystemFontOfSize:_currentFontSize * 0.9
                                                         weight:NSFontWeightRegular];

    // Reset to base
    [ts addAttribute:NSFontAttributeName            value:baseFont range:NSMakeRange(0, len)];
    [ts addAttribute:NSForegroundColorAttributeName value:baseFg   range:NSMakeRange(0, len)];
    [ts removeAttribute:NSStrikethroughStyleAttributeName          range:NSMakeRange(0, len)];
    [ts removeAttribute:NSUnderlineStyleAttributeName              range:NSMakeRange(0, len)];

    NSMutableIndexSet *fenceIdx      = [NSMutableIndexSet indexSet];
    NSMutableIndexSet *claimedInline = [NSMutableIndexSet indexSet];

    // ── Line-level pass (headings, fences, blockquotes, HRs) ────
    NSArray<NSString *> *lines = [str componentsSeparatedByString:@"\n"];
    NSUInteger lineStart = 0;
    BOOL       inFence   = NO;

    for (NSString *line in lines) {
        NSUInteger lineLen   = line.length;
        NSRange    lineRange = NSMakeRange(lineStart, lineLen);

        BOOL cursorOnLine = (cursorLoc >= lineStart && cursorLoc <= lineStart + lineLen);
        if (!cursorOnLine && cursorRange.length > 0)
            cursorOnLine = (NSIntersectionRange(cursorRange, lineRange).length > 0);

        if (inFence) {
            [fenceIdx addIndexesInRange:lineRange];
            if ([line hasPrefix:@"```"] || [line hasPrefix:@"~~~"]) {
                [ts addAttribute:NSForegroundColorAttributeName
                           value:dimColor
                           range:lineRange];
                inFence = NO;
            } else {
                [ts addAttribute:NSFontAttributeName            value:monoFont  range:lineRange];
                [ts addAttribute:NSForegroundColorAttributeName value:codeColor range:lineRange];
            }
            lineStart += lineLen + 1;
            continue;
        }

        if ([line hasPrefix:@"```"] || [line hasPrefix:@"~~~"]) {
            [fenceIdx addIndexesInRange:lineRange];
            [ts addAttribute:NSForegroundColorAttributeName
                       value:dimColor
                       range:lineRange];
            inFence = YES;
            lineStart += lineLen + 1;
            continue;
        }

        // ATX heading  #  ##  ###  …
        {
            NSUInteger h = 0;
            while (h < 6 && h < lineLen && [line characterAtIndex:h] == '#') h++;
            if (h > 0 && h < lineLen && [line characterAtIndex:h] == ' ') {
                static CGFloat kScale[] = {0, 1.75, 1.45, 1.2, 1.05, 1.0, 1.0};
                NSFont *hFont = [NSFont boldSystemFontOfSize:
                                    floor(_currentFontSize * kScale[MIN(h, 6)])];
                NSRange markerRange  = NSMakeRange(lineStart, h + 1);
                NSUInteger cLen      = lineLen > h + 1 ? lineLen - h - 1 : 0;
                NSRange contentRange = NSMakeRange(lineStart + h + 1, cLen);
                [ts addAttribute:NSFontAttributeName            value:hFont     range:lineRange];
                [ts addAttribute:NSForegroundColorAttributeName value:headColor range:contentRange];
                [ts addAttribute:NSForegroundColorAttributeName
                           value:cursorOnLine ? dimColor : bgColor
                           range:markerRange];
                if (!cursorOnLine)
                    [ts addAttribute:NSFontAttributeName value:hiddenFont range:markerRange];
                lineStart += lineLen + 1;
                continue;
            }
        }

        // Blockquote  > …
        if (lineLen >= 2 && [line hasPrefix:@"> "]) {
            NSRange markerRange  = NSMakeRange(lineStart, 2);
            NSRange contentRange = NSMakeRange(lineStart + 2, lineLen - 2);
            [ts addAttribute:NSForegroundColorAttributeName value:quoteColor range:contentRange];
            [ts addAttribute:NSForegroundColorAttributeName
                       value:cursorOnLine ? dimColor : bgColor
                       range:markerRange];
            if (!cursorOnLine)
                [ts addAttribute:NSFontAttributeName value:hiddenFont range:markerRange];
            lineStart += lineLen + 1;
            continue;
        }

        // Horizontal rule  ---  ***  ___
        {
            NSString *t = [line stringByTrimmingCharactersInSet:
                           [NSCharacterSet whitespaceCharacterSet]];
            if (t.length >= 3) {
                unichar fc = [t characterAtIndex:0];
                if (fc == '-' || fc == '*' || fc == '_') {
                    BOOL isHR = YES;
                    for (NSUInteger j = 1; j < t.length && isHR; j++)
                        if ([t characterAtIndex:j] != fc) isHR = NO;
                    if (isHR) {
                        [ts addAttribute:NSForegroundColorAttributeName
                                   value:cursorOnLine ? dimColor : bgColor
                                   range:lineRange];
                        lineStart += lineLen + 1;
                        continue;
                    }
                }
            }
        }

        lineStart += lineLen + 1;
    }

    // ── Inline pass ──────────────────────────────────────────

    static NSRegularExpression *sRxCode, *sRxBoldItal, *sRxBold, *sRxItal, *sRxStrike, *sRxLink;
    static dispatch_once_t sRxOnce;
    dispatch_once(&sRxOnce, ^{
        sRxCode     = [NSRegularExpression regularExpressionWithPattern:@"`([^`\\n]+)`"                                                                  options:0 error:nil];
        sRxBoldItal = [NSRegularExpression regularExpressionWithPattern:@"\\*{3}(.+?)\\*{3}"                                                            options:0 error:nil];
        sRxBold     = [NSRegularExpression regularExpressionWithPattern:@"\\*\\*(.+?)\\*\\*|__(.+?)__"                                                  options:0 error:nil];
        sRxItal     = [NSRegularExpression regularExpressionWithPattern:@"(?<!\\*)\\*([^\\*\\n]+)\\*(?!\\*)|(?<!_)_([^_\\n]+)_(?!_)"                   options:0 error:nil];
        sRxStrike   = [NSRegularExpression regularExpressionWithPattern:@"~~(.+?)~~"                                                                    options:0 error:nil];
        sRxLink     = [NSRegularExpression regularExpressionWithPattern:@"!?\\[([^\\]\\n]*)\\]\\(([^\\)\\n]*)\\)"                                      options:0 error:nil];
    });

    BOOL (^skip)(NSRange) = ^BOOL(NSRange r) {
        return [fenceIdx intersectsIndexesInRange:r] ||
               [claimedInline intersectsIndexesInRange:r];
    };

    void (^applyInline)(NSRange, NSUInteger, NSUInteger, NSFont *, NSArray *) =
        ^(NSRange full, NSUInteger openLen, NSUInteger closeLen,
          NSFont *font, NSArray *extraAttrs) {
        if (full.length < openLen + closeLen + 1) return;
        NSRange openR    = NSMakeRange(full.location, openLen);
        NSRange closeR   = NSMakeRange(NSMaxRange(full) - closeLen, closeLen);
        NSRange contentR = NSMakeRange(full.location + openLen,
                                       full.length - openLen - closeLen);
        BOOL active = (cursorLoc >= full.location && cursorLoc <= NSMaxRange(full));
        if (!active && cursorRange.length > 0)
            active = NSIntersectionRange(cursorRange, full).length > 0;
        if (font) {
            [ts addAttribute:NSFontAttributeName value:font range:contentR];
            NSFont *markerFont = active ? font : baseFont;
            [ts addAttribute:NSFontAttributeName value:markerFont range:openR];
            [ts addAttribute:NSFontAttributeName value:markerFont range:closeR];
        }
        for (NSUInteger k = 0; k + 1 < extraAttrs.count; k += 2)
            [ts addAttribute:extraAttrs[k] value:extraAttrs[k+1] range:contentR];
        NSColor *mc = active ? dimColor : bgColor;
        [ts addAttribute:NSForegroundColorAttributeName value:mc range:openR];
        [ts addAttribute:NSForegroundColorAttributeName value:mc range:closeR];
        if (!active) {
            [ts addAttribute:NSFontAttributeName value:hiddenFont range:openR];
            [ts addAttribute:NSFontAttributeName value:hiddenFont range:closeR];
        }
    };

    // Inline code  `…`
    [sRxCode enumerateMatchesInString:str options:0 range:NSMakeRange(0, len)
                     usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
        (void)f; (void)stop;
        if (skip(m.range)) return;
        [claimedInline addIndexesInRange:m.range];
        applyInline(m.range, 1, 1, monoFont,
                    @[NSForegroundColorAttributeName, codeColor]);
    }];

    // Bold+italic  ***…***
    [sRxBoldItal enumerateMatchesInString:str options:0 range:NSMakeRange(0, len)
                     usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
        (void)f; (void)stop;
        if (skip(m.range)) return;
        [claimedInline addIndexesInRange:m.range];
        applyInline(m.range, 3, 3, boldItalicFont, @[]);
    }];

    // Bold  **…**  or  __…__
    [sRxBold enumerateMatchesInString:str options:0 range:NSMakeRange(0, len)
                     usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
        (void)f; (void)stop;
        if (skip(m.range)) return;
        [claimedInline addIndexesInRange:m.range];
        applyInline(m.range, 2, 2, boldFont, @[]);
    }];

    // Italic  *…*  or  _…_
    [sRxItal enumerateMatchesInString:str options:0 range:NSMakeRange(0, len)
                     usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
        (void)f; (void)stop;
        if (skip(m.range)) return;
        [claimedInline addIndexesInRange:m.range];
        applyInline(m.range, 1, 1, italicFont, @[]);
    }];

    // Strikethrough  ~~…~~
    [sRxStrike enumerateMatchesInString:str options:0 range:NSMakeRange(0, len)
                     usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
        (void)f; (void)stop;
        if (skip(m.range)) return;
        [claimedInline addIndexesInRange:m.range];
        applyInline(m.range, 2, 2, nil,
                    @[NSStrikethroughStyleAttributeName, @(NSUnderlineStyleSingle),
                      NSForegroundColorAttributeName, quoteColor]);
    }];

    // Links  [text](url)  and images  ![alt](url)
    [sRxLink enumerateMatchesInString:str options:0 range:NSMakeRange(0, len)
                     usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
        (void)f; (void)stop;
        if (skip(m.range)) return;
        NSRange full      = m.range;
        NSRange textRange = [m rangeAtIndex:1];
        BOOL active = (cursorLoc >= full.location && cursorLoc <= NSMaxRange(full));
        if (!active && cursorRange.length > 0)
            active = NSIntersectionRange(cursorRange, full).length > 0;
        if (active) {
            [ts addAttribute:NSForegroundColorAttributeName value:headColor range:full];
        } else {
            [ts addAttribute:NSForegroundColorAttributeName value:bgColor range:full];
            if (textRange.location != NSNotFound && textRange.length > 0) {
                [ts addAttribute:NSForegroundColorAttributeName value:headColor range:textRange];
                // Shrink only the syntax around the text: "[" / "![" and "](url)"
                [ts addAttribute:NSFontAttributeName value:hiddenFont
                           range:NSMakeRange(full.location, textRange.location - full.location)];
                [ts addAttribute:NSFontAttributeName value:hiddenFont
                           range:NSMakeRange(NSMaxRange(textRange), NSMaxRange(full) - NSMaxRange(textRange))];
            } else {
                [ts addAttribute:NSFontAttributeName value:hiddenFont range:full];
            }
        }
    }];

    // Dim a leading YAML front-matter block so it reads as metadata, not prose.
    // Applied last so it overrides the per-line/inline passes above.
    NSUInteger fmCount = [self frontMatterLineCount:lines];
    if (fmCount) {
        NSUInteger fmChars = 0;
        for (NSUInteger k = 0; k < fmCount; k++) fmChars += [lines[k] length] + 1;
        fmChars = MIN(fmChars, len);
        [ts addAttribute:NSForegroundColorAttributeName value:dimColor
                   range:NSMakeRange(0, fmChars)];
    }

    [ts endEditing];
    _isHighlighting = NO;

    // Typing right after a hidden marker would otherwise inherit its tiny
    // font and background colour until the next formatting pass.
    NSFont *typingFont = _textView.typingAttributes[NSFontAttributeName];
    if (typingFont && typingFont.pointSize < 1.0) {
        NSMutableDictionary *typing = [_textView.typingAttributes mutableCopy];
        typing[NSFontAttributeName]            = baseFont;
        typing[NSForegroundColorAttributeName] = baseFg;
        [typing removeObjectForKey:NSStrikethroughStyleAttributeName];
        _textView.typingAttributes = typing;
    }

    // Re-apply focus dimming: this pass rewrote the real foreground colors the
    // temporary attributes sit on top of.
    if (_focusMode) [self applyFocusMode];
}

// ── Font helpers ──────────────────────────────────────────

- (NSFont *)currentFont {
    if ([_fontFamily isEqualToString:@"sans"])
        return [NSFont systemFontOfSize:_currentFontSize weight:NSFontWeightRegular];
    if ([_fontFamily isEqualToString:@"serif"])
        return [NSFont fontWithName:@"Georgia" size:_currentFontSize]
            ?: [NSFont userFontOfSize:_currentFontSize];
    return [NSFont monospacedSystemFontOfSize:_currentFontSize weight:NSFontWeightRegular];
}

- (void)applyFont {
    // Save font prefs
    [[NSUserDefaults standardUserDefaults] setObject:_fontFamily forKey:kFontFamilyKey];
    [[NSUserDefaults standardUserDefaults] setDouble:_currentFontSize forKey:kFontSizeKey];

    NSFont *font = [self currentFont];
    NSMutableParagraphStyle *para = [[NSMutableParagraphStyle alloc] init];
    para.lineSpacing = _currentLineSpacing;
    NSDictionary *attrs = @{
        NSFontAttributeName            : font,
        NSForegroundColorAttributeName : [self iaTextColor],
        NSParagraphStyleAttributeName  : para,
    };
    _textView.typingAttributes = attrs;
    _textView.font = font;
    [_rulerView setNeedsDisplay:YES];
    if ([self isRichTextMode]) return;  // don't flatten rich-text attributes
    NSRange all = NSMakeRange(0, _textView.textStorage.length);
    [_textView.textStorage setAttributes:attrs range:all];
    [self applyWYSIWYMFormatting];
}

- (IBAction)applyParagraphStyle:(id)sender {
    NSInteger level = [(NSMenuItem *)sender tag];  // 0 = Normal, 1-6 = H1-H6
    static CGFloat sizes[] = {0, 28, 22, 18, 14, 13, 12};
    NSRange sel = _textView.selectedRange;
    NSString *str = _textView.string;
    NSRange paraRange = [str paragraphRangeForRange:sel];
    NSFont *font = (level == 0)
        ? [self currentFont]
        : [NSFont boldSystemFontOfSize:sizes[level]];
    [_textView.textStorage addAttribute:NSFontAttributeName value:font range:paraRange];
    _isDirty = YES;
    [self updateTitle];
}

- (IBAction)showTextColorPicker:(id)sender {
    NSColorPanel *cp = [NSColorPanel sharedColorPanel];
    cp.color      = [self iaTextColor];
    cp.target     = self;
    cp.action     = @selector(colorPanelColorChanged:);
    cp.continuous = YES;
    [cp orderFront:nil];
}

- (void)colorPanelColorChanged:(id)sender {
    _customTextColor = [NSColorPanel sharedColorPanel].color;
    NSError *err = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:_customTextColor
                                         requiringSecureCoding:NO error:&err];
    if (data) [[NSUserDefaults standardUserDefaults] setObject:data forKey:kCustomTextColorKey];
    [self applyTheme];
    [self applyFont];
}

- (IBAction)resetTextColor:(id)sender {
    _customTextColor = nil;
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kCustomTextColorKey];
    [self applyTheme];
    [self applyFont];
}

- (IBAction)setFontMono:(id)sender  { _fontFamily = @"mono";  [self applyFont]; }
- (IBAction)setFontSans:(id)sender  { _fontFamily = @"sans";  [self applyFont]; }
- (IBAction)setFontSerif:(id)sender { _fontFamily = @"serif"; [self applyFont]; }

- (IBAction)fontSizeUp:(id)sender {
    _currentFontSize = MIN(_currentFontSize + 2.0, 72.0);
    [self applyFont];
}
- (IBAction)fontSizeDown:(id)sender {
    _currentFontSize = MAX(_currentFontSize - 2.0, 8.0);
    [self applyFont];
}
- (IBAction)setFontSize:(id)sender {
    _currentFontSize = (CGFloat)[(NSMenuItem *)sender tag];
    [self applyFont];
}

- (IBAction)setLineSpacing:(id)sender {
    _currentLineSpacing = [(NSMenuItem *)sender tag] / 10.0;
    // Save line spacing pref
    [[NSUserDefaults standardUserDefaults] setDouble:_currentLineSpacing forKey:kLineSpacingKey];
    [self applyFont];
}

// ── View ──────────────────────────────────────────────────

- (IBAction)toggleLineNumbers:(id)sender {
    _scrollView.rulersVisible = !_scrollView.rulersVisible;
}

// ── NSWindowDelegate ──────────────────────────────────────

- (void)windowDidResize:(NSNotification *)note {
    [self updateTextContainerInset];
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    if (!_isDirty) return YES;
    NSAlert *alert = [self unsavedChangesAlertWithAction:@"close"];
    NSModalResponse r = [alert runModal];
    if (r == NSAlertFirstButtonReturn)  { return [self doSave]; }
    if (r == NSAlertSecondButtonReturn) { return YES; }
    return NO;
}

// ── Helpers ───────────────────────────────────────────────

// Whitespace-delimited word count of an arbitrary string.
- (NSUInteger)wordCountOf:(NSString *)text {
    NSUInteger words = 0, len = text.length;
    BOOL inWord = NO;
    for (NSUInteger i = 0; i < len; i++) {
        unichar c = [text characterAtIndex:i];
        BOOL space = (c == ' ' || c == '\t' || c == '\n' || c == '\r');
        if (!space && !inWord) { words++; inWord = YES; }
        else if (space)        { inWord = NO; }
    }
    return words;
}

- (void)updateStatusBar {
    NSString *text = _textView.string ?: @"";

    // Count the body only — a YAML front-matter block is metadata, not prose.
    // Rich-text (.docx/.doc) documents never have Markdown front matter.
    NSString *body = text;
    if (![self isRichTextMode] && [_fileFormat isEqualToString:@"md"]) {
        NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
        NSUInteger fmCount = [self frontMatterLineCount:lines];
        if (fmCount) {
            NSUInteger fmChars = 0;
            for (NSUInteger k = 0; k < fmCount; k++) fmChars += [lines[k] length] + 1;
            fmChars = MIN(fmChars, text.length);
            body = [text substringFromIndex:fmChars];
        }
    }

    NSUInteger chars = body.length;
    NSUInteger words = [self wordCountOf:body];

    // Cursor line/column are relative to the whole document.
    NSRange sel = _textView.selectedRange;
    NSUInteger pos = (sel.location == NSNotFound) ? 0 : sel.location;
    NSUInteger ln = 1, col = 1;
    for (NSUInteger i = 0; i < pos && i < text.length; i++) {
        if ([text characterAtIndex:i] == '\n') { ln++; col = 1; }
        else                                    { col++; }
    }

    // Word count, with an optional goal: "Words: 420 / 1000 (42%) ✓".
    NSInteger goal = [[NSUserDefaults standardUserDefaults] integerForKey:kWordGoalKey];
    NSString *wordStr;
    if (goal > 0) {
        NSUInteger pct = (NSUInteger)((words * 100) / (NSUInteger)goal);
        wordStr = [NSString stringWithFormat:@"Words: %lu / %ld (%lu%%)%@",
            (unsigned long)words, (long)goal, (unsigned long)pct,
            words >= (NSUInteger)goal ? @" ✓" : @""];
    } else {
        wordStr = [NSString stringWithFormat:@"Words: %lu", (unsigned long)words];
    }

    // Reading time at 200 wpm (Markdown/plain text only).
    NSString *readStr = @"";
    if (![self isRichTextMode] && words > 0) {
        NSUInteger mins = (words + 199) / 200;
        readStr = [NSString stringWithFormat:@"     ~%lu min read", (unsigned long)mins];
    }

    // Selection count replaces reading time while text is selected.
    NSString *selStr = @"";
    if (sel.location != NSNotFound && sel.length > 0) {
        NSString *selText = [text substringWithRange:sel];
        selStr = [NSString stringWithFormat:@"     Sel: %lu words, %lu chars",
            (unsigned long)[self wordCountOf:selText], (unsigned long)selText.length];
        readStr = @"";
    }

    NSString *ver = [[NSBundle mainBundle]
        objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?";
    NSString *fmt = _fileFormat ? _fileFormat.uppercaseString : @"TXT";
    _statusBar.stringValue = [NSString stringWithFormat:
        @"v%@  [%@]     %@     Chars: %lu%@%@     Ln %lu, Col %lu",
        ver, fmt, wordStr, (unsigned long)chars, readStr, selStr,
        (unsigned long)ln, (unsigned long)col];
}

- (void)updateTitle {
    NSString *name = _currentFilePath ? _currentFilePath.lastPathComponent : @"Untitled";
    self.window.title = _isDirty
        ? [NSString stringWithFormat:@"%@ — Notepad •", name]
        : [NSString stringWithFormat:@"%@ — Notepad",   name];
    [self.window setDocumentEdited:_isDirty];
}

- (BOOL)confirmDiscardWithAction:(NSString *)action {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText     = @"Unsaved Changes";
    alert.informativeText = [NSString stringWithFormat:
        @"You have unsaved changes. Are you sure you want to %@?", action];
    [alert addButtonWithTitle:@"Discard Changes"];
    [alert addButtonWithTitle:@"Cancel"];
    return [alert runModal] == NSAlertFirstButtonReturn;
}

- (NSAlert *)unsavedChangesAlertWithAction:(NSString *)action {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText     = @"Unsaved Changes";
    alert.informativeText = [NSString stringWithFormat:
        @"Do you want to save your changes before you %@?", action];
    [alert addButtonWithTitle:@"Save"];
    [alert addButtonWithTitle:@"Don't Save"];
    [alert addButtonWithTitle:@"Cancel"];
    return alert;
}

// ── Pandoc Export ────────────────────────────────────────

- (NSString *)findPandoc {
    NSArray<NSString *> *candidates = @[
        @"/opt/homebrew/bin/pandoc",
        @"/usr/local/bin/pandoc",
        @"/usr/bin/pandoc",
    ];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in candidates)
        if ([fm isExecutableFileAtPath:p]) return p;
    return nil;
}

// Pandoc derives the output format from the destination extension, so the
// caller only needs to supply that extension (plus any writer-specific args).
- (void)exportWithExtension:(NSString *)ext
                displayName:(NSString *)displayName
                  extraArgs:(NSArray<NSString *> *)extraArgs {
    NSString *pandocPath = [self findPandoc];
    if (!pandocPath) {
        [self showError:@"Pandoc is not installed.\n\nInstall it with:\n\n    brew install pandoc"];
        return;
    }

    // Export what's on screen: flush unsaved edits to disk first (or to a
    // temp Markdown file for a never-saved document) so the output isn't stale.
    NSString *sourcePath = _currentFilePath;
    NSString *tempPath   = nil;
    if (sourcePath) {
        if (_isDirty && ![self doSave]) return;
    } else {
        tempPath   = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"notepad_export_%@.md",
                       NSProcessInfo.processInfo.globallyUniqueString]];
        NSError *err = nil;
        [_textView.string writeToFile:tempPath atomically:YES encoding:NSUTF8StringEncoding error:&err];
        if (err) { [self showError:err.localizedDescription]; return; }
        sourcePath = tempPath;
    }

    NSSavePanel *panel = [NSSavePanel savePanel];
    UTType *uttype = [UTType typeWithFilenameExtension:ext];
    if (uttype) panel.allowedContentTypes = @[uttype];
    NSString *stem = _currentFilePath
        ? _currentFilePath.lastPathComponent.stringByDeletingPathExtension
        : @"Untitled";
    panel.nameFieldStringValue = [stem stringByAppendingPathExtension:ext];

    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result != NSModalResponseOK) {
            if (tempPath) [[NSFileManager defaultManager] removeItemAtPath:tempPath error:nil];
            return;
        }
        NSString *destPath    = panel.URL.path;
        NSString *srcSnapshot = sourcePath;
        NSString *tmpSnapshot = tempPath;

        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableArray<NSString *> *args = [NSMutableArray arrayWithObjects:srcSnapshot, @"-o", destPath, nil];
            [args addObjectsFromArray:extraArgs];

            NSTask *task     = [[NSTask alloc] init];
            task.launchPath  = pandocPath;
            task.arguments   = args;
            NSPipe *errPipe  = [NSPipe pipe];
            task.standardError = errPipe;
            [task launch];
            [task waitUntilExit];

            if (tmpSnapshot) [[NSFileManager defaultManager] removeItemAtPath:tmpSnapshot error:nil];

            if (task.terminationStatus == 0) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSWorkspace sharedWorkspace] selectFile:destPath inFileViewerRootedAtPath:@""];
                });
            } else {
                NSData   *errData = [errPipe.fileHandleForReading readDataToEndOfFile];
                NSString *errMsg  = [[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding]
                                    ?: @"Unknown error.";
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self showError:[NSString stringWithFormat:@"Export to %@ failed:\n\n%@",
                                     displayName, errMsg]];
                });
            }
        });
    }];
}

// HTML and PDF export natively, reusing the Markdown preview renderer
// (markdownToHTML:) so no external tool is required. Word/ePub/LaTeX still go
// through Pandoc below.

// A self-contained, light-theme HTML document for export: the preview markup
// with its CSS inlined, copy buttons hidden, and task boxes made non-clickable.
// A <base> tag pointing at the source directory lets relative image references
// (assets/…) resolve.
- (NSString *)standaloneExportHTML {
    NSString *body  = [self markdownToHTML:_textView.string];

    // Prefer a front-matter title:, else the file name, else "Untitled".
    NSArray<NSString *> *lines = [_textView.string componentsSeparatedByString:@"\n"];
    NSUInteger fmCount = [self frontMatterLineCount:lines];
    NSString *title = fmCount ? [self frontMatterTitle:lines count:fmCount] : nil;
    if (!title) title = _currentFilePath
        ? _currentFilePath.lastPathComponent.stringByDeletingPathExtension
        : @"Untitled";

    NSString *baseTag = @"";
    if (_currentFilePath) {
        NSURL *dirURL = [NSURL fileURLWithPath:[_currentFilePath stringByDeletingLastPathComponent]
                                   isDirectory:YES];
        baseTag = [NSString stringWithFormat:@"<base href='%@'>", dirURL.absoluteString];
    }

    // Light theme always, so exported files read well on white paper / default
    // browser backgrounds regardless of the app's current appearance.
    return [NSString stringWithFormat:
        @"<!DOCTYPE html><html><head><meta charset='utf-8'>"
        "<title>%@</title>%@<style>"   // title is escaped below
        "body{font-family:-apple-system,sans-serif;font-size:15px;line-height:1.7;"
        "max-width:none;margin:0;padding:32px 48px;color:#000000;background:#FFFFFF;}"
        "h1,h2,h3,h4,h5,h6{font-weight:700;margin-top:1.4em;margin-bottom:.3em;color:#2458A5;}"
        "h1{font-size:1.7em;}h2{font-size:1.3em;}h3{font-size:1.1em;}"
        "p{margin:.5em 0;}"
        "code{font-family:Menlo,Monaco,monospace;background:#E8E6E3;color:inherit;padding:1px 5px;font-size:.88em;border-radius:4px;}"
        "hr{border:none;border-top:1px solid #C8C6C3;margin:1.2em 0;}"
        "del{opacity:.55;}"
        "mark{background:#FFE680;color:inherit;padding:0 2px;border-radius:3px;}"
        "sub,sup{line-height:0;}"
        ".task{display:flex;align-items:baseline;gap:8px;margin:0 0 .3em 4px;}"
        ".task input{width:15px;height:15px;margin:0;transform:translateY(2px);flex:none;pointer-events:none;}"
        ".code-block{position:relative;border-radius:8px;margin:1em 0;overflow:hidden;}"
        ".code-pre{margin:0;padding:14px 16px;font-family:Menlo,Monaco,monospace;font-size:.88em;overflow-x:auto;white-space:pre-wrap;overflow-wrap:break-word;background:#E8E6E3;color:inherit;}"
        ".copy-btn{display:none;}"
        "@media print{body{padding:0;}.code-pre,pre,blockquote,table{break-inside:avoid;}}"
        "</style></head><body>%@</body></html>",
        [self htmlEscape:title], baseTag, body];
}

- (IBAction)exportAsHTML:(id)sender {
    (void)sender;
    NSSavePanel *panel = [NSSavePanel savePanel];
    UTType *uttype = [UTType typeWithFilenameExtension:@"html"];
    if (uttype) panel.allowedContentTypes = @[uttype];
    NSString *stem = _currentFilePath
        ? _currentFilePath.lastPathComponent.stringByDeletingPathExtension
        : @"Untitled";
    panel.nameFieldStringValue = [stem stringByAppendingPathExtension:@"html"];

    NSString *html = [self standaloneExportHTML];
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result != NSModalResponseOK) return;
        NSError *err = nil;
        [html writeToFile:panel.URL.path atomically:YES
                 encoding:NSUTF8StringEncoding error:&err];
        if (err) { [self showError:[NSString stringWithFormat:
            @"Export to HTML failed:\n\n%@", err.localizedDescription]]; return; }
        [[NSWorkspace sharedWorkspace] selectFile:panel.URL.path inFileViewerRootedAtPath:@""];
    }];
}

- (IBAction)exportAsPDF:(id)sender {
    (void)sender;
    NSSavePanel *panel = [NSSavePanel savePanel];
    UTType *uttype = [UTType typeWithFilenameExtension:@"pdf"];
    if (uttype) panel.allowedContentTypes = @[uttype];
    NSString *stem = _currentFilePath
        ? _currentFilePath.lastPathComponent.stringByDeletingPathExtension
        : @"Untitled";
    panel.nameFieldStringValue = [stem stringByAppendingPathExtension:@"pdf"];

    NSString *html = [self standaloneExportHTML];
    NSURL *baseURL = _currentFilePath
        ? [NSURL fileURLWithPath:[_currentFilePath stringByDeletingLastPathComponent]
                     isDirectory:YES]
        : nil;
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result != NSModalResponseOK) return;
        ExportPDFRenderer *renderer = [[ExportPDFRenderer alloc] init];
        [renderer renderHTML:html baseURL:baseURL toPDF:panel.URL.path
                     onError:^(NSString *message) {
            [self showError:[NSString stringWithFormat:
                @"Export to PDF failed:\n\n%@", message]];
        }];
    }];
}

- (IBAction)exportAsWord:(id)sender {
    [self exportWithExtension:@"docx" displayName:@"Word"
                    extraArgs:@[]];
}
- (IBAction)exportAsEPUB:(id)sender {
    NSString *title = _currentFilePath
        ? _currentFilePath.lastPathComponent.stringByDeletingPathExtension
        : @"Untitled";
    [self exportWithExtension:@"epub" displayName:@"ePub"
                    extraArgs:@[@"--metadata", [NSString stringWithFormat:@"title:%@", title]]];
}
- (IBAction)exportAsLatex:(id)sender {
    [self exportWithExtension:@"tex" displayName:@"LaTeX"
                    extraArgs:@[@"--standalone"]];
}

- (void)showError:(NSString *)message {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText     = @"Error";
    alert.informativeText = message;
    alert.alertStyle      = NSAlertStyleCritical;
    [alert runModal];
}

@end

// ============================================================
// MARK: - Application Delegate (document window manager)
// ============================================================

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    (void)note;
    _editors = [NSMutableArray array];

    NSString *pending = gPendingOpenPath; gPendingOpenPath = nil;
    EditorWindowController *first = [self openEditorWithPath:pending];
    [first buildMenu];   // builds the one app-wide menu

    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [NSApp activateIgnoringOtherApps:YES];
#pragma clang diagnostic pop
    }
}

// Creates a document window (optionally loading a file) and tracks it so it
// stays alive until its window closes.
- (EditorWindowController *)openEditorWithPath:(NSString *)path {
    EditorWindowController *c = [[EditorWindowController alloc] initWithFilePath:path];
    [_editors addObject:c];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(editorWindowWillClose:)
                                                 name:NSWindowWillCloseNotification
                                               object:c.window];
    // Cascade each new window from the previous one so they don't stack exactly.
    if (_editors.count > 1) {
        NSWindow *prev = _editors[_editors.count - 2].window;
        NSPoint origin = NSMakePoint(NSMinX(prev.frame), NSMaxY(prev.frame));
        [c.window setFrameTopLeftPoint:[c.window cascadeTopLeftFromPoint:origin]];
    }
    [c.window makeKeyAndOrderFront:nil];
    return c;
}

- (void)editorWindowWillClose:(NSNotification *)note {
    NSWindow *w = note.object;
    EditorWindowController *found = nil;
    for (EditorWindowController *c in _editors) {
        if (c.window == w) { found = c; break; }
    }
    if (!found) return;
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSWindowWillCloseNotification
                                                  object:w];
    [found teardown];
    [_editors removeObject:found];
}

// ── File menu: New / New Window / Open ────────────────────

- (IBAction)newDocument:(id)sender    { (void)sender; [self openEditorWithPath:nil]; }
- (IBAction)newWindow:(id)sender      { (void)sender; [self openEditorWithPath:nil]; }

- (IBAction)openDocument:(id)sender {
    (void)sender;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowsMultipleSelection = NO;
    panel.canChooseDirectories    = NO;
    panel.allowedContentTypes     = @[];
    if ([panel runModal] != NSModalResponseOK) return;
    [self openEditorWithPath:panel.URL.path];
}

- (BOOL)application:(NSApplication *)sender openFile:(NSString *)filename {
    (void)sender;
    if (!_editors) {           // launched by opening a file, before didFinishLaunching
        gPendingOpenPath = [filename copy];
        return YES;
    }
    [self openEditorWithPath:filename];
    return YES;
}

// ── Open Recent (menu delegate on the recent submenu) ─────

- (void)menuNeedsUpdate:(NSMenu *)menu {
    if (![menu.title isEqualToString:@"Open Recent"]) return;
    [menu removeAllItems];
    NSArray<NSURL *> *recent = [[NSDocumentController sharedDocumentController] recentDocumentURLs];
    for (NSURL *url in recent) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:url.lastPathComponent
                                                     action:@selector(openRecentFile:)
                                              keyEquivalent:@""];
        item.representedObject = url;
        item.target = self;
        [menu addItem:item];
    }
    if (recent.count > 0) [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *clear = [[NSMenuItem alloc] initWithTitle:@"Clear Menu"
                                                   action:@selector(clearRecentDocuments:)
                                            keyEquivalent:@""];
    clear.target = [NSDocumentController sharedDocumentController];
    [menu addItem:clear];
}

- (IBAction)openRecentFile:(id)sender {
    NSURL *url = [(NSMenuItem *)sender representedObject];
    [self openEditorWithPath:url.path];
}

// ── Termination ───────────────────────────────────────────

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app {
    (void)app;
    return YES;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    (void)sender;
    for (EditorWindowController *c in [_editors copy]) {
        if (!c.isDirty) continue;
        [c.window makeKeyAndOrderFront:nil];
        NSAlert *alert = [c unsavedChangesAlertWithAction:@"quit"];
        NSModalResponse r = [alert runModal];
        if (r == NSAlertFirstButtonReturn)       { if (![c doSave]) return NSTerminateCancel; }
        else if (r == NSAlertSecondButtonReturn) { continue; }   // Don't Save
        else                                     { return NSTerminateCancel; }
    }
    return NSTerminateNow;
}

@end

// ============================================================
// MARK: - ExportPDFRenderer implementation
// ============================================================

// Keeps live renderers alive until their async print operation finishes.
static NSMutableArray<ExportPDFRenderer *> *gActivePDFRenderers;

@implementation ExportPDFRenderer {
    WKWebView                 *_web;
    NSString                  *_destPath;
    void (^_onError)(NSString *);
}

- (void)renderHTML:(NSString *)html
           baseURL:(NSURL *)baseURL
             toPDF:(NSString *)destPath
           onError:(void (^)(NSString *))onError {
    _destPath = [destPath copy];
    _onError  = [onError copy];

    // US Letter width in points (8.5in × 72). The width drives line wrapping and
    // the PDF page size; createPDF captures the full content height.
    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    _web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 612, 792)
                              configuration:cfg];
    _web.navigationDelegate = self;

    static dispatch_once_t once;
    dispatch_once(&once, ^{ gActivePDFRenderers = [NSMutableArray array]; });
    [gActivePDFRenderers addObject:self];

    [_web loadHTMLString:html baseURL:baseURL];
}

- (void)finishWithError:(NSString *)message {
    if (message && _onError) _onError(message);
    _web.navigationDelegate = nil;
    [gActivePDFRenderers removeObject:self];   // releases self
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    (void)navigation;
    // Let layout and any images settle, then capture with WebKit's headless PDF
    // API. (An offscreen print operation does not lay the content out and runs
    // pagination away into blank pages, so createPDF is used instead.)
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        WKPDFConfiguration *pdfCfg = [[WKPDFConfiguration alloc] init];
        [webView createPDFWithConfiguration:pdfCfg completionHandler:^(NSData *data, NSError *err) {
            if (err || !data) {
                [self finishWithError:err.localizedDescription ?: @"PDF generation failed."];
                return;
            }
            NSError *werr = nil;
            [data writeToFile:self->_destPath options:NSDataWritingAtomic error:&werr];
            if (werr) { [self finishWithError:werr.localizedDescription]; return; }
            [[NSWorkspace sharedWorkspace] selectFile:self->_destPath inFileViewerRootedAtPath:@""];
            [self finishWithError:nil];
        }];
    });
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    (void)webView; (void)navigation;
    [self finishWithError:error.localizedDescription ?: @"Failed to render the document."];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    (void)webView; (void)navigation;
    [self finishWithError:error.localizedDescription ?: @"Failed to render the document."];
}

@end

// ============================================================
// MARK: - main
// ============================================================

int main(int /*argc*/, const char * /*argv*/[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        app.activationPolicy = NSApplicationActivationPolicyRegular;

        AppDelegate *delegate = [[AppDelegate alloc] init];
        app.delegate = delegate;

        [app run];
    }
    return 0;
}
