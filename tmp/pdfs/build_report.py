from pathlib import Path
from xml.sax.saxutils import escape

from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (
    BaseDocTemplate,
    Frame,
    KeepTogether,
    PageBreak,
    PageTemplate,
    Paragraph,
    Spacer,
    Table,
    TableStyle,
)

ROOT = Path("/Users/willem/code/kilog")
OUT = ROOT / "output/pdf/macbook-iso-keychron-port-report.pdf"
OUT.parent.mkdir(parents=True, exist_ok=True)

FONT_DIR = Path("/System/Library/Fonts/Supplemental")
pdfmetrics.registerFont(TTFont("Arial", str(FONT_DIR / "Arial.ttf")))
pdfmetrics.registerFont(TTFont("Arial-Bold", str(FONT_DIR / "Arial Bold.ttf")))
pdfmetrics.registerFont(TTFont("Arial-Italic", str(FONT_DIR / "Arial Italic.ttf")))
pdfmetrics.registerFont(TTFont("Arial-Unicode", str(FONT_DIR / "Arial Unicode.ttf")))

PAGE_W, PAGE_H = A4
NAVY = colors.HexColor("#152238")
BLUE = colors.HexColor("#2563EB")
TEAL = colors.HexColor("#0F766E")
INK = colors.HexColor("#1F2937")
MUTED = colors.HexColor("#64748B")
PALE = colors.HexColor("#EFF6FF")
PALE_TEAL = colors.HexColor("#ECFDF5")
LINE = colors.HexColor("#CBD5E1")
WHITE = colors.white

styles = getSampleStyleSheet()
styles.add(ParagraphStyle(
    "TitleCustom", fontName="Arial-Bold", fontSize=27, leading=32,
    textColor=WHITE, alignment=TA_LEFT, spaceAfter=10,
))
styles.add(ParagraphStyle(
    "SubtitleCustom", fontName="Arial", fontSize=12.5, leading=18,
    textColor=colors.HexColor("#DCE7F7"), alignment=TA_LEFT,
))
styles.add(ParagraphStyle(
    "H1Custom", fontName="Arial-Bold", fontSize=16, leading=20,
    textColor=NAVY, spaceBefore=10, spaceAfter=7, keepWithNext=True,
))
styles.add(ParagraphStyle(
    "H2Custom", fontName="Arial-Bold", fontSize=11.5, leading=15,
    textColor=TEAL, spaceBefore=8, spaceAfter=4, keepWithNext=True,
))
styles.add(ParagraphStyle(
    "BodyCustom", fontName="Arial", fontSize=9.2, leading=13.2,
    textColor=INK, spaceAfter=6,
))
styles.add(ParagraphStyle(
    "SmallCustom", fontName="Arial", fontSize=7.6, leading=10.6,
    textColor=MUTED, spaceAfter=3,
))
styles.add(ParagraphStyle(
    "CardTitle", fontName="Arial-Bold", fontSize=11.5, leading=15,
    textColor=NAVY, spaceAfter=4,
))
styles.add(ParagraphStyle(
    "CardBody", fontName="Arial", fontSize=9.2, leading=13.5,
    textColor=INK,
))
styles.add(ParagraphStyle(
    "TableHead", fontName="Arial-Bold", fontSize=8.2, leading=10,
    textColor=WHITE,
))
styles.add(ParagraphStyle(
    "TableBody", fontName="Arial", fontSize=8.0, leading=10.5,
    textColor=INK,
))
styles.add(ParagraphStyle(
    "CodeCustom", fontName="Courier", fontSize=7.3, leading=9.2,
    textColor=colors.HexColor("#0F172A"), leftIndent=5 * mm, rightIndent=5 * mm,
    borderColor=LINE, borderWidth=0.5, borderPadding=6, backColor=colors.HexColor("#F8FAFC"),
    spaceBefore=4, spaceAfter=7,
))
styles.add(ParagraphStyle(
    "BulletCustom", fontName="Arial", fontSize=9.1, leading=13,
    textColor=INK, leftIndent=5 * mm, firstLineIndent=-3.5 * mm, spaceAfter=4,
))


def link(label, url):
    return f'<link href="{url}" color="#2563EB"><u>{escape(label)}</u></link>'


def p(text, style="BodyCustom"):
    return Paragraph(text, styles[style])


def bullet(text):
    return p("• " + text, "BulletCustom")


def header_footer(canvas, doc):
    canvas.saveState()
    if doc.page > 1:
        canvas.setStrokeColor(LINE)
        canvas.setLineWidth(0.4)
        canvas.line(18 * mm, PAGE_H - 14 * mm, PAGE_W - 18 * mm, PAGE_H - 14 * mm)
        canvas.setFont("Arial", 7.5)
        canvas.setFillColor(MUTED)
        canvas.drawString(18 * mm, PAGE_H - 10.5 * mm, "MacBook ISO - Keychron-style character layer")
        canvas.drawRightString(PAGE_W - 18 * mm, PAGE_H - 10.5 * mm, "Deep research - 4 Sep 2026")
    canvas.setFont("Arial", 7.5)
    canvas.setFillColor(MUTED)
    canvas.drawString(18 * mm, 10 * mm, "wivdvo/custom_keychron @ bd4757f - macOS implementation report")
    canvas.drawRightString(PAGE_W - 18 * mm, 10 * mm, str(doc.page))
    canvas.restoreState()


doc = BaseDocTemplate(
    str(OUT), pagesize=A4,
    leftMargin=18 * mm, rightMargin=18 * mm,
    topMargin=19 * mm, bottomMargin=16 * mm,
    title="Implementing custom_keychron behavior on a built-in ISO MacBook keyboard",
    author="OpenAI Codex",
    subject="Evidence-backed macOS implementation guide",
)
frame = Frame(doc.leftMargin, doc.bottomMargin, doc.width, doc.height, id="main")
doc.addPageTemplates([PageTemplate(id="all", frames=[frame], onPage=header_footer)])

story = []

# Cover
cover = Table([
    [Paragraph("IMPLEMENTATION REPORT", ParagraphStyle(
        "Eyebrow", fontName="Arial-Bold", fontSize=8, leading=10,
        textColor=colors.HexColor("#8BD8D0"), tracking=1.3,
    ))],
    [p("Implementing <i>custom_keychron</i> behavior on a built-in ISO MacBook keyboard", "TitleCustom")],
    [p("A Mac-only port of the momentary German-character layer, with source audit, ready-to-import Karabiner rule, limitations, and verification steps.", "SubtitleCustom")],
], colWidths=[doc.width])
cover.setStyle(TableStyle([
    ("BACKGROUND", (0, 0), (-1, -1), NAVY),
    ("LEFTPADDING", (0, 0), (-1, -1), 13 * mm),
    ("RIGHTPADDING", (0, 0), (-1, -1), 13 * mm),
    ("TOPPADDING", (0, 0), (-1, 0), 12 * mm),
    ("BOTTOMPADDING", (0, 0), (-1, 0), 2 * mm),
    ("TOPPADDING", (0, 1), (-1, 1), 3 * mm),
    ("BOTTOMPADDING", (0, 1), (-1, 1), 4 * mm),
    ("TOPPADDING", (0, 2), (-1, 2), 2 * mm),
    ("BOTTOMPADDING", (0, 2), (-1, 2), 12 * mm),
]))
story += [cover, Spacer(1, 10 * mm)]

answer_card = Table([[p("Recommendation", "CardTitle"), p(
    "Keep macOS on <b>ABC or U.S.</b> and use <b>Karabiner-Elements</b> to turn the spare ISO key beside left Shift into a held virtual modifier. While held, map <b>[ ; ' -</b> to <b>ü ö ä ß</b>; Shift produces <b>Ü Ö Ä ?</b>. Scope it to the built-in keyboard.",
    "CardBody")]], colWidths=[38 * mm, doc.width - 38 * mm])
answer_card.setStyle(TableStyle([
    ("BACKGROUND", (0, 0), (-1, -1), PALE_TEAL),
    ("BOX", (0, 0), (-1, -1), 0.8, colors.HexColor("#99D5C9")),
    ("VALIGN", (0, 0), (-1, -1), "TOP"),
    ("LEFTPADDING", (0, 0), (-1, -1), 6 * mm),
    ("RIGHTPADDING", (0, 0), (-1, -1), 6 * mm),
    ("TOPPADDING", (0, 0), (-1, -1), 5 * mm),
    ("BOTTOMPADDING", (0, 0), (-1, -1), 5 * mm),
]))
story += [answer_card, Spacer(1, 7 * mm)]

meta = Table([
    [p("Target", "SmallCustom"), p("Apple built-in ISO keyboard; after login", "BodyCustom")],
    [p("Repository", "SmallCustom"), p("wivdvo/custom_keychron, commit bd4757f (9 Jul 2026)", "BodyCustom")],
    [p("Current tool", "SmallCustom"), p("Karabiner-Elements 16.2.0 (30 Aug 2026)", "BodyCustom")],
    [p("Assumption", "SmallCustom"), p("Repository's exact character positions; US/ABC logical base", "BodyCustom")],
], colWidths=[32 * mm, doc.width - 32 * mm])
meta.setStyle(TableStyle([
    ("LINEBELOW", (0, 0), (-1, -2), 0.35, LINE),
    ("VALIGN", (0, 0), (-1, -1), "TOP"),
    ("LEFTPADDING", (0, 0), (-1, -1), 2 * mm),
    ("RIGHTPADDING", (0, 0), (-1, -1), 2 * mm),
    ("TOPPADDING", (0, 0), (-1, -1), 2.5 * mm),
    ("BOTTOMPADDING", (0, 0), (-1, -1), 2.5 * mm),
]))
story += [meta, Spacer(1, 6 * mm), p(
    "The companion JSON is importable and contains the recommended layer plus a separately enableable Caps-Lock-as-Escape parity rule.",
    "SmallCustom")]

story.append(PageBreak())

# What the repo does
story += [p("1. What the repository actually does", "H1Custom")]
story += [p(
    "The firmware is a custom QMK keymap for a Keychron K3 Max ISO. It uses Mac base/Fn, Windows base/Fn, and a fifth umlaut layer. The spare ISO key is <font name='Courier'>LT(UMLAUT, KC_NO)</font>: tapping it emits nothing; holding it selects the fifth layer. Only four cells on that layer are non-transparent, so other keys and Fn behavior fall through. "
    + link("Keymap source, lines 38-110", "https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/keymap/keymap.c#L38-L110")
)]

mapping = Table([
    [p("Physical position", "TableHead"), p("Held ISO", "TableHead"), p("Shift + held ISO", "TableHead")],
    [p("[", "TableBody"), p("ü", "TableBody"), p("Ü", "TableBody")],
    [p(";", "TableBody"), p("ö", "TableBody"), p("Ö", "TableBody")],
    [p("'", "TableBody"), p("ä", "TableBody"), p("Ä", "TableBody")],
    [p("-", "TableBody"), p("ß", "TableBody"), p("?", "TableBody")],
], colWidths=[doc.width * .45, doc.width * .275, doc.width * .275])
mapping.setStyle(TableStyle([
    ("BACKGROUND", (0, 0), (-1, 0), NAVY),
    ("GRID", (0, 0), (-1, -1), 0.4, LINE),
    ("ROWBACKGROUNDS", (0, 1), (-1, -1), [WHITE, colors.HexColor("#F8FAFC")]),
    ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
    ("LEFTPADDING", (0, 0), (-1, -1), 3 * mm),
    ("RIGHTPADDING", (0, 0), (-1, -1), 3 * mm),
    ("TOPPADDING", (0, 0), (-1, -1), 2.5 * mm),
    ("BOTTOMPADDING", (0, 0), (-1, -1), 2.5 * mm),
]))
story += [mapping, Spacer(1, 5 * mm)]

story += [p("The clever but costly part", "H2Custom"), p(
    "Every host is configured with the plain German input layout. QMK then emits German-layout scancodes that reconstruct a logical U.S. base. The source swaps Y/Z and defines <b>17</b> custom printable paths for shifted symbols and dead keys. Its helper removes physical Shift, emits a selected scancode, then restores Shift; dead-key paths append Space. "
    + link("Handler, lines 224-355", "https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/keymap/keymap.c#L224-L355")
)]
story += [bullet("The repository documentation repeatedly says 16 custom keycodes; the source enum contains 17."),
          bullet("Physical Caps Lock is Escape; Fn+that position is Caps Lock."),
          bullet("The 17 synthesized printable keys do not auto-repeat: each is emitted as one completed tap on key-down."),
          bullet("Command/Control/Option are not stripped by the QMK helper, so modified symbol shortcuts are not guaranteed to behave like a native U.S. layout.")]

story += [p("Hardware-only additions", "H2Custom"), p(
    "The code also fixes the Keychron RGB matrix to solid white while preserving on/off state, and shows a one-shot battery animation after wireless connection. Those are not portable to Apple's internal keyboard: its white backlight and battery belong to the Mac, not a separately programmable keyboard controller. "
    + link("RGB", "https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/keymap/keymap.c#L114-L148") + " · "
    + link("battery", "https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/keymap/keymap.c#L150-L221")
)]

warning = Table([[p("Evidence boundary", "CardTitle"), p(
    "The repository says the keymap compiled, but its plan also says the physical flash/test phase had not started. Treat the source as strong evidence of intended behavior, not as proof of every real-device edge case.", "CardBody")]], colWidths=[38 * mm, doc.width - 38 * mm])
warning.setStyle(TableStyle([
    ("BACKGROUND", (0, 0), (-1, -1), colors.HexColor("#FFF7ED")),
    ("BOX", (0, 0), (-1, -1), 0.7, colors.HexColor("#FDBA74")),
    ("VALIGN", (0, 0), (-1, -1), "TOP"),
    ("LEFTPADDING", (0, 0), (-1, -1), 5 * mm),
    ("RIGHTPADDING", (0, 0), (-1, -1), 5 * mm),
    ("TOPPADDING", (0, 0), (-1, -1), 4 * mm),
    ("BOTTOMPADDING", (0, 0), (-1, -1), 4 * mm),
]))
story += [Spacer(1, 3 * mm), warning]

story.append(PageBreak())

# Recommendation and comparison
story += [p("2. The Mac-only design", "H1Custom"), p(
    "Do not copy the repository's German-host indirection unless you need cross-platform scancode parity. On one Mac, ABC/U.S. already gives the desired U.S. letters and symbols. The missing feature is only a held state plus four outputs. Karabiner-Elements directly supports this with a variable that is set on key-down, cleared on key-up, and tested by conditions. "
    + link("Virtual modifier pattern", "https://karabiner-elements.pqrs.org/docs/json/extra/virtual-modifier/") + "."
)]

flow = Table([
    [p("ISO key down", "TableHead"), p("Variable = 1", "TableHead"), p("Target key", "TableHead"), p("ABC compose output", "TableHead")],
    [p("Tap: no key event", "TableBody"), p("Held state only", "TableBody"), p("[ ; ' -", "TableBody"), p("ü ö ä ß", "TableBody")],
    [p("ISO key up", "TableBody"), p("Variable = 0", "TableBody"), p("All keys", "TableBody"), p("Normal ABC/U.S.", "TableBody")],
], colWidths=[doc.width * .22, doc.width * .22, doc.width * .22, doc.width * .34])
flow.setStyle(TableStyle([
    ("BACKGROUND", (0, 0), (-1, 0), TEAL),
    ("GRID", (0, 0), (-1, -1), 0.4, LINE),
    ("ROWBACKGROUNDS", (0, 1), (-1, -1), [PALE_TEAL, WHITE]),
    ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
    ("LEFTPADDING", (0, 0), (-1, -1), 2.5 * mm),
    ("RIGHTPADDING", (0, 0), (-1, -1), 2.5 * mm),
    ("TOPPADDING", (0, 0), (-1, -1), 3 * mm),
    ("BOTTOMPADDING", (0, 0), (-1, -1), 3 * mm),
]))
story += [flow, Spacer(1, 5 * mm)]

story += [p("Why it works", "H2Custom")]
story += [bullet("ABC composes ü/ö/ä with Option-U followed by u/o/a; Option-S emits ß. Apple documents dead-key composition and Keyboard Viewer. " + link("Apple accented-character guide", "https://support.apple.com/guide/mac-help/enter-characters-with-accent-marks-on-mac-mh27474/26/mac/26") + "."),
          bullet("Independent read-only verification against Apple's bundled ABC layout data returned Option-S = ß, Option-U then u = ü, and Option-U then Shift-u = Ü."),
          bullet("Shift-specific rules come first. Karabiner removes mandatory modifiers from outputs, so the first compose event is Option-U without physical Shift; Shift is added only to the final letter. " + link("Modifier semantics", "https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/from/modifiers/") + "."),
          bullet("Command, Control, Option, and Fn are deliberately not optional in the character rules. Those chords bypass text composition and retain normal shortcut behavior."),
          bullet("The rule is limited to <font name='Courier'>is_built_in_keyboard</font> and to ABC/U.S. input-source identifiers.")]

story += [p("Options compared", "H2Custom")]
comparison = Table([
    [p("Approach", "TableHead"), p("Fidelity", "TableHead"), p("Cost / risk", "TableHead"), p("Verdict", "TableHead")],
    [p("Karabiner variable + ABC/U.S.", "TableBody"), p("Exact useful layer", "TableBody"), p("Background service; permissions; compose sequence", "TableBody"), p("Recommended", "TableBody")],
    [p("Karabiner + German + full remap", "TableBody"), p("Closest firmware clone", "TableBody"), p("Y/Z plus 17 symbol/dead-key paths", "TableBody"), p("Only for semantic parity", "TableBody")],
    [p("Custom layout + ISO→Right Option", "TableBody"), p("Can emit Unicode directly", "TableBody"), p("Consumes a real modifier; more maintenance", "TableBody"), p("Niche", "TableBody")],
    [p("hidutil alone", "TableBody"), p("Static 1:1 remap only", "TableBody"), p("No state, conditions, or sequence", "TableBody"), p("Insufficient", "TableBody")],
    [p("Switch input source while held", "TableBody"), p("Direct German positions", "TableBody"), p("Global state and timing hazards", "TableBody"), p("Avoid", "TableBody")],
], colWidths=[doc.width * .27, doc.width * .20, doc.width * .34, doc.width * .19], repeatRows=1)
comparison.setStyle(TableStyle([
    ("BACKGROUND", (0, 0), (-1, 0), NAVY),
    ("GRID", (0, 0), (-1, -1), 0.35, LINE),
    ("ROWBACKGROUNDS", (0, 1), (-1, -1), [WHITE, colors.HexColor("#F8FAFC")]),
    ("VALIGN", (0, 0), (-1, -1), "TOP"),
    ("LEFTPADDING", (0, 0), (-1, -1), 2.4 * mm),
    ("RIGHTPADDING", (0, 0), (-1, -1), 2.4 * mm),
    ("TOPPADDING", (0, 0), (-1, -1), 2.2 * mm),
    ("BOTTOMPADDING", (0, 0), (-1, -1), 2.2 * mm),
]))
story += [comparison, Spacer(1, 4 * mm), p(
    "Apple's TN2450 confirms that <font name='Courier'>hidutil UserKeyMapping</font> is only a source-to-destination HID usage table and that mappings are lost at restart or when the keyboard service disappears. "
    + link("Apple TN2450", "https://developer.apple.com/library/archive/technotes/tn2450/_index.html") + "."
)]

story.append(PageBreak())

# Install
story += [p("3. Install and enable", "H1Custom")]
steps = [
    ("Install", "Install Karabiner-Elements 16.2.0 or later. Complete the prompts for background services, Accessibility, and the DriverKit virtual keyboard. The current installation page lists Input Monitoring too; the newer required-settings page says Accessibility normally covers it."),
    ("Choose ABC/U.S.", "System Settings > Keyboard > Text Input > Edit. Select ABC or U.S. This lets ordinary keys remain untouched."),
    ("Identify the ISO key", "Open Karabiner-EventViewer > Capture Raw Input Events, select the built-in keyboard, and press the key immediately right of left Shift. It will usually be non_us_backslash."),
    ("Resolve ISO swapping", "Set Karabiner's Virtual Keyboard type to ISO. If raw capture reports grave_accent_and_tilde instead, replace the trigger name once in the JSON or enable Devices > Swap ISO layout-specific keys."),
    ("Import", "Copy the companion JSON into ~/.config/karabiner/assets/complex_modifications/. Then open Complex Modifications > Add predefined rule and enable the first rule."),
    ("Optional parity", "Enable the second rule only if you also want Caps Lock to act as Escape and Fn/Globe+Caps to act as Caps Lock."),
]
step_rows = []
for idx, (title, body) in enumerate(steps, 1):
    step_rows.append([
        Paragraph(str(idx), ParagraphStyle("StepNo", fontName="Arial-Bold", fontSize=12, textColor=WHITE, alignment=TA_CENTER)),
        [p(title, "CardTitle"), p(body, "CardBody")],
    ])
step_table = Table(step_rows, colWidths=[12 * mm, doc.width - 12 * mm])
step_table.setStyle(TableStyle([
    ("BACKGROUND", (0, 0), (0, -1), BLUE),
    ("ROWBACKGROUNDS", (1, 0), (1, -1), [PALE, WHITE]),
    ("GRID", (0, 0), (-1, -1), 0.35, LINE),
    ("VALIGN", (0, 0), (-1, -1), "TOP"),
    ("LEFTPADDING", (0, 0), (0, -1), 2 * mm),
    ("RIGHTPADDING", (0, 0), (0, -1), 2 * mm),
    ("TOPPADDING", (0, 0), (0, -1), 5 * mm),
    ("BOTTOMPADDING", (0, 0), (0, -1), 4 * mm),
    ("LEFTPADDING", (1, 0), (1, -1), 5 * mm),
    ("RIGHTPADDING", (1, 0), (1, -1), 5 * mm),
    ("TOPPADDING", (1, 0), (1, -1), 3.5 * mm),
    ("BOTTOMPADDING", (1, 0), (1, -1), 3.5 * mm),
]))
story += [step_table, Spacer(1, 6 * mm)]

story += [p("Authoritative setup references", "H2Custom")]
story += [bullet(link("Karabiner installation", "https://karabiner-elements.pqrs.org/docs/getting-started/installation/") + " and " + link("required macOS settings", "https://karabiner-elements.pqrs.org/docs/manual/misc/required-macos-settings/") + "."),
          bullet(link("Apple input-source settings", "https://support.apple.com/guide/mac-help/change-input-sources-settings-mchl84525d76/mac") + "."),
          bullet(link("EventViewer raw input", "https://karabiner-elements.pqrs.org/docs/manual/operation/eventviewer/") + ", " + link("ISO keyboard type", "https://karabiner-elements.pqrs.org/docs/manual/configuration/configure-keyboard-type/") + ", and " + link("non-ANSI key names", "https://karabiner-elements.pqrs.org/docs/help/troubleshooting/symbols-with-non-ansi-keyboard/") + "."),
          bullet(link("Custom rule directory and UI", "https://karabiner-elements.pqrs.org/docs/json/location/") + ".")]

story += [p("Core of the rule", "H2Custom")]
code = escape('''ISO key-down -> set_variable("macbook_iso_umlaut_layer", 1)
ISO key-up   -> set_variable("macbook_iso_umlaut_layer", 0)

if layer == 1 and key == "open_bracket":
    Option-U, then U        # ü
if layer == 1 and Shift + key == "open_bracket":
    Option-U, then Shift-U  # Ü''')
story += [p(code.replace("\n", "<br/>"), "CodeCustom"), p(
    "The shipped JSON contains all eight ordered target rules (four shifted, then four unshifted), the built-in-device condition, and ABC/U.S. input-source guards.", "SmallCustom")]

story.append(PageBreak())

# Verification, security, sources
story += [p("4. Verification and boundaries", "H1Custom")]
checks = [
    "Tap ISO alone: nothing is emitted.",
    "Hold ISO and type [ ; ' - : the result is üöäß.",
    "Hold Shift+ISO and type [ ; ' - : the result is ÜÖÄ?.",
    "Hold ISO and type unrelated keys: they remain normal.",
    "Command/Control/Option/Fn chords on the four targets remain ordinary shortcuts.",
    "Toggle Caps Lock and test the three umlauts plus ß.",
    "In EventViewer > Variables, confirm the layer returns to 0 after every ISO release, including fast rolls.",
]
for check in checks:
    story.append(bullet(check))

story += [p("Known limitations", "H2Custom")]
story += [bullet("The exact ISO event name must be measured on the user's MacBook. macOS and Karabiner can swap the two ISO-specific keys."),
          bullet("The four synthesized outputs intentionally do not auto-repeat. This avoids ambiguous repeat of multi-event compose sequences and matches the repository's custom tap behavior."),
          bullet("Test Shift+ISO+target on the exact hardware. If raw EventViewer misses it, the keyboard matrix may not register that three-key combination. " + link("Karabiner troubleshooting", "https://karabiner-elements.pqrs.org/docs/help/troubleshooting/cannot-use-some-key-combination/") + "."),
          bullet("The character rule disables itself under non-ABC/U.S. input sources. EventViewer's Variables tab shows the active identifier."),
          bullet("This report targets the signed-in session. It does not claim FileVault preboot support."),
          bullet("Keychron Bluetooth host selection, 2.4 GHz switching, keyboard-battery LEDs, and RGB effects have no internal-MacBook equivalent.")]

story += [p("Permissions and privacy", "H2Custom"), p(
    "Karabiner requires privileged background components because it receives and rewrites keyboard events, then emits them through a DriverKit virtual keyboard. Apple describes the sensitivity of Input Monitoring; Karabiner states that keyboard events and configuration remain local and are not collected. Review these permissions as part of the decision. "
    + link("Apple Input Monitoring", "https://support.apple.com/en-asia/guide/mac-help/mchl4cedafb6/mac") + " · "
    + link("Karabiner privacy", "https://karabiner-elements.pqrs.org/docs/privacy/") + "."
)]

story += [p("5. Sources and research notes", "H1Custom")]
source_rows = [
    ("Repository keymap", "wivdvo, commit bd4757f, 9 Jul 2026", "https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/keymap/keymap.c"),
    ("Repository plan", "wivdvo, commit bd4757f; build/test status and known risks", "https://github.com/wivdvo/custom_keychron/blob/bd4757f7614d583715602da8efac9eb72d727959/PLAN.md"),
    ("Karabiner virtual modifier", "pqrs.org, updated 21 Jan 2026", "https://karabiner-elements.pqrs.org/docs/json/extra/virtual-modifier/"),
    ("Karabiner variable and modifier schema", "pqrs.org, current Aug-Sep 2026", "https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to/set-variable/"),
    ("Karabiner EventViewer", "pqrs.org, updated 30 Aug 2026", "https://karabiner-elements.pqrs.org/docs/manual/operation/eventviewer/"),
    ("Karabiner 16.2.0", "pqrs-org, released 30 Aug 2026", "https://github.com/pqrs-org/Karabiner-Elements/releases/tag/v16.2.0"),
    ("Apple TN2450", "Apple Developer, 2017; canonical hidutil schema", "https://developer.apple.com/library/archive/technotes/tn2450/_index.html"),
    ("Apple accented characters", "Apple Mac Help for macOS 26, accessed 4 Sep 2026", "https://support.apple.com/guide/mac-help/enter-characters-with-accent-marks-on-mac-mh27474/26/mac/26"),
    ("Apple input sources", "Apple Mac Help, accessed 4 Sep 2026", "https://support.apple.com/guide/mac-help/change-input-sources-settings-mchl84525d76/mac"),
]
rows = [[p("Source", "TableHead"), p("Publisher / date / use", "TableHead")]]
for label, detail, url in source_rows:
    rows.append([p(link(label, url), "TableBody"), p(detail, "TableBody")])
sources_table = Table(rows, colWidths=[doc.width * .35, doc.width * .65], repeatRows=1)
sources_table.setStyle(TableStyle([
    ("BACKGROUND", (0, 0), (-1, 0), NAVY),
    ("GRID", (0, 0), (-1, -1), 0.35, LINE),
    ("ROWBACKGROUNDS", (0, 1), (-1, -1), [WHITE, colors.HexColor("#F8FAFC")]),
    ("VALIGN", (0, 0), (-1, -1), "TOP"),
    ("LEFTPADDING", (0, 0), (-1, -1), 2.5 * mm),
    ("RIGHTPADDING", (0, 0), (-1, -1), 2.5 * mm),
    ("TOPPADDING", (0, 0), (-1, -1), 2.2 * mm),
    ("BOTTOMPADDING", (0, 0), (-1, -1), 2.2 * mm),
]))
story += [sources_table, Spacer(1, 5 * mm), p(
    "Research stopped after the repository behavior, source contradictions, current macOS mechanism, ISO identification, permissions, alternatives, and executable configuration had primary support or an explicit limitation. Remaining uncertainty requires the user's exact MacBook, not more broad searching.", "SmallCustom")]

doc.build(story)
print(OUT)
