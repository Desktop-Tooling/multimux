/// Tactile Concrete & Analog Studio theme tokens and layered physical shading helpers.
module multimux.theme;

import std.format : format;
import std.math : fabs;
import dew;
import dui.theme;
import multimux.model;

/// Warm cast-concrete & dark zinc studio palette built around layered shading
/// rather than high-contrast wireframe borders.
ThemeTokens concreteStudioTokens() @safe @nogc pure nothrow
{
    ThemeTokens t;
    t.colors.windowBackground          = ColorRgba.rgb(228, 228, 219); // #E4E4DB cast concrete
    t.colors.controlBackground         = ColorRgba.rgb(240, 240, 232); // #F0F0E8 raised keycap
    t.colors.groupedBackground         = ColorRgba.rgb(218, 218, 209); // #DADAD1 recessed slab
    t.colors.sidebarBackground         = ColorRgba.rgb(235, 235, 228); // #EBEBE4 side plate
    t.colors.toolbarBackground         = ColorRgba.rgb(26, 27, 30);    // #1A1B1E dark zinc top rail
    t.colors.label                     = ColorRgba.rgb(28, 28, 30);    // #1C1C1E etched ink
    t.colors.secondaryLabel            = ColorRgba.rgb(92, 92, 86);    // #5C5C56 muted legend
    t.colors.tertiaryLabel             = ColorRgba.rgb(126, 126, 118); // #7E7E76 subtle tick
    t.colors.quaternaryLabel           = ColorRgba.rgb(162, 162, 152);
    t.colors.separator                 = ColorRgba.rgba(148, 148, 138, 140);
    t.colors.accent                    = ColorRgba.rgb(217, 119, 6);   // #D97706 warm analog amber
    t.colors.accentPressed             = ColorRgba.rgb(180, 83, 9);    // #B45309 depressed amber
    t.colors.onAccent                  = ColorRgba.rgb(255, 253, 247);
    t.colors.controlBorder             = ColorRgba.rgba(163, 163, 152, 190);
    t.colors.focusRing                 = ColorRgba.rgba(217, 119, 6, 180);
    t.colors.destructive               = ColorRgba.rgb(185, 28, 28);
    t.colors.onDestructive             = ColorRgba.rgb(255, 250, 250);
    t.colors.textFieldBackground       = ColorRgba.rgb(24, 25, 29);    // recessed dark readout
    t.colors.searchFieldBackground     = ColorRgba.rgb(24, 25, 29);
    t.colors.selectedContentBackground = ColorRgba.rgb(142, 142, 132);
    t.colors.selectedText              = ColorRgba.rgb(255, 255, 252);
    t.colors.checkboxStroke            = ColorRgba.rgb(100, 100, 94);
    t.colors.checkboxFill              = ColorRgba.rgb(217, 119, 6);
    t.colors.switchTrackOff            = ColorRgba.rgb(34, 35, 39);
    t.colors.switchTrackOn             = ColorRgba.rgb(22, 128, 68);   // warm emerald active
    t.colors.switchThumb               = ColorRgba.rgb(236, 236, 230);

    t.colors.cardBackground            = ColorRgba.rgb(234, 234, 226); // #EAEAE2 concrete plate
    t.colors.cardBorder                = ColorRgba.rgba(176, 176, 166, 185);
    t.colors.popoverBackground         = ColorRgba.rgb(242, 242, 235);
    t.colors.mutedBackground           = ColorRgba.rgb(214, 214, 205); // #D6D6CD inset strip
    t.colors.hoverBackground           = ColorRgba.rgb(246, 246, 240);
    t.colors.pressedBackground         = ColorRgba.rgb(206, 206, 196);
    t.colors.disabledBackground        = ColorRgba.rgb(210, 210, 202);
    t.colors.disabledLabel             = ColorRgba.rgb(142, 142, 134);
    t.colors.success                   = ColorRgba.rgb(34, 197, 94);
    t.colors.warning                   = ColorRgba.rgb(245, 158, 11);
    t.colors.backdrop                  = ColorRgba.rgba(12, 13, 16, 215);

    t.metrics.radiusControl = 4;
    t.metrics.radiusGroup   = 6;
    t.metrics.radiusSheet   = 8;
    return t;
}

/// Multi-layer soft ambient drop shadow under an elevated concrete plate.
void paintLayeredShadow(ref DisplayList list, float x, float y, float w, float h, float radius = 6) @safe nothrow
{
    list.fillRoundedRect(x + 2, y + 6, w, h, radius + 2, ColorRgba.rgba(22, 22, 20, 18));
    list.fillRoundedRect(x + 1, y + 3, w, h, radius + 1, ColorRgba.rgba(22, 22, 20, 26));
    list.fillRoundedRect(x, y + 1, w, h, radius, ColorRgba.rgba(22, 22, 20, 32));
}

/// Draw a raised concrete slab with top-left highlight and bottom-right ambient edge.
void paintConcretePlate(ref DisplayList list, float x, float y, float w, float h,
    float radius = 6, ColorRgba face = ColorRgba.rgb(235, 235, 227)) @safe nothrow
{
    paintLayeredShadow(list, x, y, w, h, radius);
    // Subtle outer lip
    list.fillRoundedRect(x, y, w, h, radius, ColorRgba.rgb(184, 184, 174));
    // Inner face
    list.fillRoundedRect(x + 1, y + 1, w - 2, h - 2, radius > 1 ? radius - 1 : 0, face);
    // Specular top highlight rim
    list.fillRect(x + radius, y + 1, w - radius * 2, 1.5f, ColorRgba.rgba(255, 255, 252, 190));
    // Soft bottom shade rim
    list.fillRect(x + radius, y + h - 2.5f, w - radius * 2, 1.5f, ColorRgba.rgba(130, 130, 120, 110));
}

/// Draw a recessed carved well (inset shadow at top/left, faint catchlight at bottom).
void paintRecessedWell(ref DisplayList list, float x, float y, float w, float h,
    float radius = 4, ColorRgba fill = ColorRgba.rgb(22, 23, 27)) @safe nothrow
{
    // Bottom catchlight lip
    list.fillRoundedRect(x, y + 1, w, h, radius, ColorRgba.rgba(255, 255, 250, 140));
    // Deep recessed base
    list.fillRoundedRect(x, y, w, h, radius, fill);
    // Multi-step top inner shadow
    list.fillRect(x + 2, y + 1, w - 4, 3, ColorRgba.rgba(0, 0, 0, 140));
    list.fillRect(x + 2, y + 4, w - 4, 3, ColorRgba.rgba(0, 0, 0, 65));
    // Left inner shadow
    list.fillRect(x + 1, y + 2, 2.5f, h - 4, ColorRgba.rgba(0, 0, 0, 85));
}

/// Draw an emissive analog LED indicator with soft concentric halo.
void paintAnalogLed(ref DisplayList list, float cx, float cy, float r,
    bool lit, ColorRgba onColor = ColorRgba.rgb(46, 213, 115),
    ColorRgba offColor = ColorRgba.rgb(52, 66, 58)) @safe nothrow
{
    // Recessed metal bezel ring
    list.fillCircle(cx, cy, r + 2.0f, ColorRgba.rgba(30, 30, 28, 120));
    list.fillCircle(cx, cy + 0.8f, r + 1.4f, ColorRgba.rgba(255, 255, 250, 110));
    if (lit)
    {
        // Soft ambient glow halo
        list.fillCircle(cx, cy, r * 2.4f, ColorRgba.rgba(onColor.r, onColor.g, onColor.b, 38));
        list.fillCircle(cx, cy, r * 1.6f, ColorRgba.rgba(onColor.r, onColor.g, onColor.b, 78));
        // Emissive bulb
        list.fillCircle(cx, cy, r, onColor);
        // Glass specular dot
        list.fillCircle(cx - r * 0.28f, cy - r * 0.28f, r * 0.35f, ColorRgba.rgba(255, 255, 255, 210));
    }
    else
    {
        list.fillCircle(cx, cy, r, offColor);
        list.fillCircle(cx - r * 0.25f, cy - r * 0.25f, r * 0.28f, ColorRgba.rgba(255, 255, 255, 55));
    }
}

/// Paint a tactile vertical studio fader inside `(x, y, w, h)` with dB graduation ticks,
/// carved guide slot, unity (0 dB) detent line, and brushed metallic fader cap.
void paintVerticalFader(ref DisplayList list, float x, float y, float w, float h,
    float volume, bool enabled, bool activeDrag) @safe
{
    const float slotW = 14.0f;
    const float slotPadY = 12.0f;
    const float slotH = h > slotPadY * 2 ? h - slotPadY * 2 : 20.0f;
    const float slotY = y + slotPadY;
    const float slotX = x + w * 0.56f - slotW * 0.5f;

    // dB scale ticks along left side of slot
    struct TickMark { float gain; string label; }
    static immutable TickMark[] ticks = [
        TickMark(2.0f,  "+6"),
        TickMark(1.41f, "+3"),
        TickMark(1.0f,  "0"),
        TickMark(0.71f, "-3"),
        TickMark(0.50f, "-6"),
        TickMark(0.25f, "-12"),
        TickMark(0.0f,  "-inf"),
    ];

    foreach (tk; ticks)
    {
        const frac = tk.gain / 2.0f;
        const ty = slotY + slotH * (1.0f - frac);
        const isUnity = fabs(tk.gain - 1.0f) < 0.01f;
        auto tickCol = isUnity
            ? ColorRgba.rgb(180, 95, 20)
            : ColorRgba.rgb(122, 122, 114);
        // Short graduation tick
        list.fillRect(slotX - 10, ty - 0.5f, isUnity ? 8 : 5, isUnity ? 1.5f : 1.0f, tickCol);
        list.fillRect(slotX + slotW + 2, ty - 0.5f, isUnity ? 8 : 5, isUnity ? 1.5f : 1.0f, tickCol);
        // Scale label
        list.textRun(x + 2, ty + 3.0f, 9.0f, isUnity, tk.label, tickCol);
    }

    // Carved recessed slot housing
    paintRecessedWell(list, slotX, slotY, slotW, slotH, 3, ColorRgba.rgb(19, 20, 24));
    // Central metal slide rail
    list.fillRect(slotX + slotW * 0.5f - 1.5f, slotY + 4, 3.0f, slotH - 8, ColorRgba.rgb(9, 10, 12));

    // Active energy bar below knob when enabled
    float clamped = volume;
    if (clamped < 0.0f) clamped = 0.0f;
    if (clamped > 2.0f) clamped = 2.0f;
    const float frac = clamped / 2.0f;
    const float knobCy = slotY + slotH * (1.0f - frac);
    const float fillTop = knobCy;
    const float fillH = (slotY + slotH - 3) - fillTop;
    if (enabled && fillH > 1.0f)
    {
        auto meterCol = (clamped > 1.02f)
            ? ColorRgba.rgba(245, 158, 11, 210)
            : ColorRgba.rgba(46, 213, 115, 195);
        list.fillRect(slotX + slotW * 0.5f - 1.5f, fillTop, 3.0f, fillH, meterCol);
    }

    // Brushed metallic fader cap with multi-layer drop shadow
    const float capW = 34.0f;
    const float capH = 22.0f;
    const float capX = slotX + slotW * 0.5f - capW * 0.5f;
    const float capY = knobCy - capH * 0.5f;

    // Physical shadow cast onto concrete plate
    list.fillRoundedRect(capX + 1, capY + 5, capW, capH, 3, ColorRgba.rgba(0, 0, 0, 58));
    list.fillRoundedRect(capX, capY + 2, capW, capH, 3, ColorRgba.rgba(0, 0, 0, 75));

    // Cap body
    auto capOuter = enabled ? ColorRgba.rgb(54, 56, 62) : ColorRgba.rgb(120, 120, 116);
    auto capTop   = enabled ? ColorRgba.rgb(198, 200, 204) : ColorRgba.rgb(182, 182, 176);
    auto capMid   = enabled ? ColorRgba.rgb(152, 154, 160) : ColorRgba.rgb(160, 160, 154);
    auto capLow   = enabled ? ColorRgba.rgb(112, 114, 120) : ColorRgba.rgb(138, 138, 132);

    list.fillRoundedRect(capX, capY, capW, capH, 3, capOuter);
    // Concave top/mid/bottom metallic shading bands
    list.fillRect(capX + 1.5f, capY + 1.5f, capW - 3.0f, 5.5f, capTop);
    list.fillRect(capX + 1.5f, capY + 7.0f, capW - 3.0f, 8.0f, capMid);
    list.fillRect(capX + 1.5f, capY + 15.0f, capW - 3.0f, 5.5f, capLow);

    // Specular ridge
    list.fillRect(capX + 2, capY + 1.5f, capW - 4, 1.0f, ColorRgba.rgba(255, 255, 255, 190));

    // Classic studio red / amber center hairline indicator
    auto hairline = activeDrag
        ? ColorRgba.rgb(245, 158, 11)
        : (enabled ? ColorRgba.rgb(220, 38, 38) : ColorRgba.rgb(110, 110, 106));
    list.fillRect(capX + 2, knobCy - 1.0f, capW - 4, 2.0f, hairline);
}
