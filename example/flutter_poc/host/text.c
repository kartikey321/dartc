// Text for the stand-in engine, laid out and drawn by CoreText. host.c includes
// this file. It does what a small app of styled text needs: no placeholders,
// boxes, carets, decorations, shadows or fonts of the app.

enum { LOOKS = 32, TEXT_BYTES = 4096 };

typedef struct {
  double size, spacing, height;
  uint32_t color;
  int weight, italic;
} TextLook;

typedef struct {
  CFMutableAttributedStringRef text;
  TextLook styles[LOOKS];
  int depth, align, max_lines;
  UniChar ellipsis[8];
  int ellipsis_length;
} Builder;

// The lines of a paragraph at one width. Pictures share it with the paragraph,
// which may be disposed of or laid out again while they are still shown.
typedef struct Lines {
  int references, count;
  CTLineRef *lines;
  CGPoint *at;  // Where each baseline starts.
} Lines;

typedef struct {
  CFMutableAttributedStringRef text;
  int align, max_lines;
  UniChar ellipsis[8];
  int ellipsis_length;
  Lines *lines;
  double width, height, longest, narrowest, widest, baseline, descent;
  bool exceeded;
} Paragraph;

static void release_lines(Lines *lines) {
  if (!lines || --lines->references) return;
  for (int i = 0; i < lines->count; i++) CFRelease(lines->lines[i]);
  free(lines->lines);
  free(lines->at);
  free(lines);
}

// The bits of the lists of dart:ui that say which entries are set.
enum { SET = 1 };

static void apply(TextLook *style, const int32_t *encoded, double size,
                  double spacing, double height) {
  int set = encoded[0];
  if (set & SET << 1) style->color = (uint32_t)encoded[1];
  if (set & SET << 5) style->weight = encoded[5];
  if (set & SET << 6) style->italic = encoded[6];
  if (set & SET << 10) style->size = size;
  if (set & SET << 11) style->spacing = spacing;
  if (set & SET << 13) style->height = height;
}

static CFDictionaryRef attributes(const TextLook *style) {
  CTFontRef plain = CTFontCreateUIFontForLanguage(
      style->weight >= 600 ? kCTFontUIFontEmphasizedSystem
                           : kCTFontUIFontSystem,
      style->size, NULL);
  CTFontRef font = plain;
  if (style->italic) {
    font = CTFontCreateCopyWithSymbolicTraits(
        plain, style->size, NULL, kCTFontItalicTrait, kCTFontItalicTrait);
    if (font)
      CFRelease(plain);
    else
      font = plain;
  }
  CGFloat parts[] = {(style->color >> 16 & 255) / 255.0,
                     (style->color >> 8 & 255) / 255.0,
                     (style->color & 255) / 255.0,
                     (style->color >> 24) / 255.0};
  CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGColorRef color = CGColorCreate(space, parts);
  CGColorSpaceRelease(space);
  CFNumberRef spacing =
      CFNumberCreate(NULL, kCFNumberDoubleType, &style->spacing);
  const void *keys[] = {kCTFontAttributeName,
                        kCTForegroundColorAttributeName, kCTKernAttributeName};
  const void *values[] = {font, color, spacing};
  CFDictionaryRef result = CFDictionaryCreate(
      NULL, keys, values, style->spacing ? 3 : 2,
      &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
  CFRelease(spacing);
  CGColorRelease(color);
  CFRelease(font);
  return result;
}

void paragraph_builder_create(DartHandle, DartHandle, DartHandle, DartHandle,
                              DartHandle, double, double, DartHandle,
                              DartHandle) NAMED("ParagraphBuilder::Create");
void paragraph_push_style(Builder *, DartHandle, DartHandle, double, double,
                          double, double, double, DartHandle, DartHandle,
                          DartHandle, DartHandle, DartHandle, DartHandle,
                          DartHandle,
                          DartHandle) NAMED("ParagraphBuilder::pushStyle");
void paragraph_pop(Builder *) NAMED("ParagraphBuilder::pop");
DartHandle paragraph_add_text(Builder *,
                              DartHandle) NAMED("ParagraphBuilder::addText");
void paragraph_build(Builder *, DartHandle) NAMED("ParagraphBuilder::build");
void paragraph_layout(Paragraph *, double) NAMED("Paragraph::layout");
void paragraph_paint(Paragraph *, Picture *, double,
                     double) NAMED("Paragraph::paint");
void paragraph_dispose(Paragraph *) NAMED("Paragraph::dispose");
double paragraph_width(Paragraph *) NAMED("Paragraph::width");
double paragraph_height(Paragraph *) NAMED("Paragraph::height");
double paragraph_longest(Paragraph *) NAMED("Paragraph::longestLine");
double paragraph_narrowest(Paragraph *) NAMED("Paragraph::minIntrinsicWidth");
double paragraph_widest(Paragraph *) NAMED("Paragraph::maxIntrinsicWidth");
double paragraph_alphabetic(Paragraph *)
    NAMED("Paragraph::alphabeticBaseline");
double paragraph_ideographic(Paragraph *)
    NAMED("Paragraph::ideographicBaseline");
bool paragraph_exceeded(Paragraph *) NAMED("Paragraph::didExceedMaxLines");
uint32_t paragraph_lines(Paragraph *) NAMED("Paragraph::getNumberOfLines");
DartHandle paragraph_boxes(Paragraph *)
    NAMED("Paragraph::getRectsForPlaceholders");

// One paragraph is built at a time.
static Builder building;

void paragraph_builder_create(DartHandle self, DartHandle encoded,
                              DartHandle strut, DartHandle family,
                              DartHandle strut_families, double size,
                              double height, DartHandle ellipsis,
                              DartHandle locale) {
  int32_t set[8] = {0};
  read_ints(encoded, set, 8);
  Builder *builder = &building;
  if (builder->text) CFRelease(builder->text);
  *builder = (Builder){CFAttributedStringCreateMutable(NULL, 0)};
  builder->styles[0] = (TextLook){14, 0, 0, 0xFFFFFFFF, 400, 0};
  builder->align = set[0] & SET << 1 ? set[1] : 4;
  if (set[0] & SET << 3) builder->styles[0].weight = set[3];
  if (set[0] & SET << 5) builder->max_lines = set[5];
  if (set[0] & SET << 8) builder->styles[0].size = size;
  if (set[0] & SET << 11) {
    uint8_t bytes[32];
    intptr_t length = read_string(ellipsis, bytes, sizeof bytes);
    CFStringRef string = CFStringCreateWithBytes(NULL, bytes, length,
                                                 kCFStringEncodingUTF8, false);
    builder->ellipsis_length = CFStringGetLength(string) < 8
                                   ? CFStringGetLength(string)
                                   : 8;
    CFStringGetCharacters(string,
                          CFRangeMake(0, builder->ellipsis_length),
                          builder->ellipsis);
    CFRelease(string);
  }
  set_address(self, (intptr_t)builder);
}

void paragraph_push_style(Builder *builder, DartHandle encoded,
                          DartHandle families, double size, double spacing,
                          double word_spacing, double height,
                          double thickness, DartHandle a, DartHandle b,
                          DartHandle c, DartHandle d, DartHandle e,
                          DartHandle f, DartHandle g, DartHandle h) {
  int32_t set[9] = {0};
  read_ints(encoded, set, 9);
  if (builder->depth == LOOKS - 1) abort();
  TextLook *style = &builder->styles[++builder->depth];
  *style = style[-1];
  apply(style, set, size, spacing, height);
}

void paragraph_pop(Builder *builder) {
  if (builder->depth) builder->depth--;
}

DartHandle paragraph_add_text(Builder *builder, DartHandle text) {
  static uint8_t bytes[TEXT_BYTES];
  intptr_t length = read_string(text, bytes, sizeof bytes);
  CFStringRef string = CFStringCreateWithBytes(NULL, bytes, length,
                                               kCFStringEncodingUTF8, false);
  if (!string) abort();
  CFDictionaryRef with = attributes(&builder->styles[builder->depth]);
  CFAttributedStringRef run = CFAttributedStringCreate(NULL, string, with);
  CFAttributedStringReplaceAttributedString(
      builder->text,
      CFRangeMake(CFAttributedStringGetLength(builder->text), 0), run);
  CFRelease(run);
  CFRelease(with);
  CFRelease(string);
  return nothing();
}

void paragraph_build(Builder *builder, DartHandle out) {
  Paragraph *paragraph = calloc(1, sizeof *paragraph);
  paragraph->text = builder->text;
  CFRetain(paragraph->text);
  paragraph->align = builder->align;
  paragraph->max_lines = builder->max_lines;
  paragraph->ellipsis_length = builder->ellipsis_length;
  memcpy(paragraph->ellipsis, builder->ellipsis, sizeof builder->ellipsis);
  set_address(out, (intptr_t)paragraph);
}

static double width_of(CTLineRef line) {
  return CTLineGetTypographicBounds(line, NULL, NULL, NULL) -
         CTLineGetTrailingWhitespaceWidth(line);
}

// The longest line without any wrapping, and the longest word.
static void intrinsic_widths(Paragraph *paragraph, CTTypesetterRef setter) {
  CFStringRef string = CFAttributedStringGetString(paragraph->text);
  CFIndex length = CFStringGetLength(string), line = 0, word = 0;
  paragraph->narrowest = paragraph->widest = 0;
  for (CFIndex i = 0; i <= length; i++) {
    UniChar at = i < length ? CFStringGetCharacterAtIndex(string, i) : '\n';
    if (at == ' ' || at == '\n') {
      if (i > word) {
        CTLineRef one =
            CTTypesetterCreateLine(setter, CFRangeMake(word, i - word));
        paragraph->narrowest = fmax(paragraph->narrowest, width_of(one));
        CFRelease(one);
      }
      word = i + 1;
    }
    if (at == '\n') {
      if (i > line) {
        CTLineRef one =
            CTTypesetterCreateLine(setter, CFRangeMake(line, i - line));
        paragraph->widest = fmax(paragraph->widest, width_of(one));
        CFRelease(one);
      }
      line = i + 1;
    }
  }
}

void paragraph_layout(Paragraph *paragraph, double width) {
  release_lines(paragraph->lines);
  CTTypesetterRef setter =
      CTTypesetterCreateWithAttributedString(paragraph->text);
  intrinsic_widths(paragraph, setter);
  if (!(width < 1e9)) width = paragraph->widest;
  CFIndex length = CFAttributedStringGetLength(paragraph->text);
  int room = 4, count = 0;
  Lines *lines = calloc(1, sizeof *lines);
  lines->references = 1;
  lines->lines = malloc(room * sizeof *lines->lines);
  lines->at = malloc(room * sizeof *lines->at);
  double y = 0;
  paragraph->longest = 0;
  paragraph->exceeded = false;
  for (CFIndex from = 0; from < length;) {
    CFIndex taken = CTTypesetterSuggestLineBreak(setter, from, width);
    if (taken < 1) taken = 1;
    bool last = paragraph->max_lines && count == paragraph->max_lines - 1 &&
                from + taken < length;
    CTLineRef line = CTTypesetterCreateLine(setter, CFRangeMake(from, taken));
    if (last) {
      paragraph->exceeded = true;
      if (paragraph->ellipsis_length) {
        CFRelease(line);
        CTLineRef rest = CTTypesetterCreateLine(
            setter, CFRangeMake(from, length - from));
        CFStringRef mark = CFStringCreateWithCharacters(
            NULL, paragraph->ellipsis, paragraph->ellipsis_length);
        CFDictionaryRef with = CFAttributedStringGetAttributes(
            paragraph->text, from, NULL);
        CFAttributedStringRef marked =
            CFAttributedStringCreate(NULL, mark, with);
        CTLineRef token = CTLineCreateWithAttributedString(marked);
        line = CTLineCreateTruncatedLine(rest, width, kCTLineTruncationEnd,
                                         token);
        CFRelease(token);
        CFRelease(marked);
        CFRelease(mark);
        CFRelease(rest);
      }
    }
    CGFloat ascent, descent, leading;
    CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
    if (count == room) {
      room *= 2;
      lines->lines = realloc(lines->lines, room * sizeof *lines->lines);
      lines->at = realloc(lines->at, room * sizeof *lines->at);
    }
    double wide = width_of(line);
    // TextAlign: left, right, center, justify, start, end.
    int align = paragraph->align;
    double flush = align == 1 || align == 5 ? 1 : align == 2 ? 0.5 : 0;
    lines->lines[count] = line;
    lines->at[count] = CGPointMake((width - wide) * flush, y + ascent);
    if (!count) {
      paragraph->baseline = ascent;
      paragraph->descent = descent;
    }
    y += ascent + descent + leading;
    paragraph->longest = fmax(paragraph->longest, wide);
    count++;
    from += taken;
    if (last) break;
  }
  lines->count = count;
  paragraph->lines = lines;
  paragraph->width = width;
  paragraph->height = ceil(y);
  CFRelease(setter);
}

void paragraph_paint(Paragraph *paragraph, Picture *picture, double x,
                     double y) {
  Rectangle *next = add_item(picture);
  *next = (Rectangle){x, y, x + paragraph->width, y + paragraph->height,
                      {0}, paragraph->lines};
  paragraph->lines->references++;
}

static void draw_lines(CGContextRef context, const Lines *lines, double x,
                       double y) {
  // The context counts y downwards, which would mirror the glyphs.
  CGContextSetTextMatrix(context, CGAffineTransformMakeScale(1, -1));
  for (int i = 0; i < lines->count; i++) {
    CGContextSetTextPosition(context, x + lines->at[i].x, y + lines->at[i].y);
    CTLineDraw(lines->lines[i], context);
  }
}

void paragraph_dispose(Paragraph *paragraph) {
  if (!paragraph) return;
  release_lines(paragraph->lines);
  CFRelease(paragraph->text);
  free(paragraph);
}

double paragraph_width(Paragraph *p) { return p->width; }
double paragraph_height(Paragraph *p) { return p->height; }
double paragraph_longest(Paragraph *p) { return p->longest; }
double paragraph_narrowest(Paragraph *p) { return p->narrowest; }
double paragraph_widest(Paragraph *p) { return p->widest; }
double paragraph_alphabetic(Paragraph *p) { return p->baseline; }
double paragraph_ideographic(Paragraph *p) {
  return p->baseline + p->descent;
}
bool paragraph_exceeded(Paragraph *p) { return p->exceeded; }
uint32_t paragraph_lines(Paragraph *p) { return p->lines->count; }
DartHandle paragraph_boxes(Paragraph *p) { return no_boxes(); }
