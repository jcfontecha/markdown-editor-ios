#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import Lexical

// MARK: - Theme System

public struct MarkdownTheme {
    public let typography: TypographyTheme
    public let colors: ColorTheme
    public let spacing: SpacingTheme
    
    public init(
        typography: TypographyTheme,
        colors: ColorTheme,
        spacing: SpacingTheme
    ) {
        self.typography = typography
        self.colors = colors
        self.spacing = spacing
    }
    
    public static let `default` = MarkdownTheme(
        typography: .default,
        colors: .default,
        spacing: .default
    )
    
    // MARK: - List Styling Presets
    
    /// Compact styling with minimal spacing
    public static let compact = MarkdownTheme(
        typography: .default,
        colors: .default,
        spacing: SpacingTheme(
            lineSpacing: 3,
            paragraphSpacing: 4,
            headingSpacing: 6,
            listSpacing: 4,
            listItemSpacing: 0,
            paragraphSpacingBefore: 0,
            headingSpacingBefore: 2,
            listSpacingBefore: 2,
            listBulletMargin: 12,
            listBulletTextSpacing: 14,
            indentSize: 24,
            bulletSizeIncrease: 2,  // Smaller bullet increase for compact
            bulletWeight: .regular,  // Regular weight for minimal style
            bulletVerticalOffset: -0.5,  // Minimal offset for compact
            cursorHeightMultiplier: 1.15,  // Slightly smaller cursor for compact
            cursorVerticalOffset: 0.0  // Top-aligned cursor
        )
    )
    
    /// Spacious styling with generous spacing
    public static let spacious = MarkdownTheme(
        typography: .default,
        colors: .default,
        spacing: SpacingTheme(
            lineSpacing: 14,
            paragraphSpacing: 12,
            headingSpacing: 16,
            listSpacing: 14,
            listItemSpacing: 2,
            paragraphSpacingBefore: 0,
            headingSpacingBefore: 16,
            listSpacingBefore: 12,
            listBulletMargin: 24,
            listBulletTextSpacing: 20,
            indentSize: 48,
            bulletSizeIncrease: 4,  // Larger bullet increase for spacious
            bulletWeight: .semibold,  // Bolder bullets for spacious style
            bulletVerticalOffset: -1.5,  // More offset for larger bullets
            cursorHeightMultiplier: 1.25,  // Larger cursor for spacious
            cursorVerticalOffset: 0.0  // Top-aligned cursor
        )
    )
    
    /// Traditional document styling
    public static let traditional = MarkdownTheme(
        typography: .default,
        colors: .default,
        spacing: SpacingTheme(
            lineSpacing: 8,
            paragraphSpacing: 20,
            headingSpacing: 24,
            listSpacing: 14,
            listItemSpacing: 4,
            paragraphSpacingBefore: 0,
            headingSpacingBefore: 10,  // Traditional spacing before headings
            listSpacingBefore: 6,
            listBulletMargin: 20,
            listBulletTextSpacing: 24,
            indentSize: 36,
            bulletSizeIncrease: 3,  // Standard bullet increase
            bulletWeight: .medium,  // Traditional medium weight
            bulletVerticalOffset: -1.0,  // Standard offset
            cursorHeightMultiplier: 1.2,  // Standard cursor height
            cursorVerticalOffset: 0.0  // Top-aligned cursor
        )
    )
}

public struct TypographyTheme {
    public let body: PlatformFont
    public let h1: PlatformFont
    public let h2: PlatformFont
    public let h3: PlatformFont
    public let h4: PlatformFont
    public let h5: PlatformFont
    public let code: PlatformFont
    /// How high every line of a paragraph or a list is, with its letters in the middle. Nil for the font's own height.
    public let bodyLineHeight: CGFloat?
    /// The same for the headings, from the first level on.
    public let headingLineHeights: [CGFloat]
    /// Added between letters, in parts of the font's size.
    public let tracking: CGFloat
    
    public init(
        body: PlatformFont,
        h1: PlatformFont,
        h2: PlatformFont,
        h3: PlatformFont,
        h4: PlatformFont,
        h5: PlatformFont,
        code: PlatformFont,
        bodyLineHeight: CGFloat? = nil,
        headingLineHeights: [CGFloat] = [],
        tracking: CGFloat = 0
    ) {
        self.body = body
        self.h1 = h1
        self.h2 = h2
        self.h3 = h3
        self.h4 = h4
        self.h5 = h5
        self.code = code
        self.bodyLineHeight = bodyLineHeight
        self.headingLineHeights = headingLineHeights
        self.tracking = tracking
    }
    
    public static let `default` = TypographyTheme(
        body: .systemFont(ofSize: 16),
        h1: .boldSystemFont(ofSize: 28),
        h2: .boldSystemFont(ofSize: 24),
        h3: .boldSystemFont(ofSize: 20),
        h4: .boldSystemFont(ofSize: 18),
        h5: .boldSystemFont(ofSize: 16),
        code: .monospacedSystemFont(ofSize: 14, weight: .regular)
    )
}

public struct ColorTheme {
    public let text: PlatformColor
    public let accent: PlatformColor
    public let code: PlatformColor
    public let codeBackground: PlatformColor
    public let codeBorder: PlatformColor
    public let quote: PlatformColor
    public let backgroundColor: PlatformColor

    public init(
        text: PlatformColor,
        accent: PlatformColor,
        code: PlatformColor,
        codeBackground: PlatformColor,
        codeBorder: PlatformColor,
        quote: PlatformColor,
        backgroundColor: PlatformColor
    ) {
        self.text = text
        self.accent = accent
        self.code = code
        self.codeBackground = codeBackground
        self.codeBorder = codeBorder
        self.quote = quote
        self.backgroundColor = backgroundColor
    }

    public static let `default` = ColorTheme(
        text: .platformLabel,
        accent: .systemBlue,
        code: .platformLabel,
        codeBackground: codeBackground,
        codeBorder: .clear,
        quote: quote,
        backgroundColor: background
    )

    #if canImport(UIKit)
    private static let codeBackground = UIColor { traits in codeBackground(isDark: traits.userInterfaceStyle == .dark) }
    private static let quote = UIColor.systemGray2
    private static let background = UIColor.systemBackground
    #else
    private static let codeBackground = NSColor(name: nil) { look in codeBackground(isDark: look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua) }
    private static let quote = NSColor.systemGray
    private static let background = NSColor.textBackgroundColor
    #endif

    private static func codeBackground(isDark: Bool) -> PlatformColor {
        isDark ? PlatformColor(white: 1.0, alpha: 0.08) : PlatformColor(white: 0.0, alpha: 0.05)
    }
}

public struct SpacingTheme {
    public let lineSpacing: CGFloat  // Space between lines within a block
    
    // Spacing after elements
    public let paragraphSpacing: CGFloat  // Space after paragraphs
    public let headingSpacing: CGFloat  // Space after headings  
    public let listSpacing: CGFloat  // Space after lists
    public let listItemSpacing: CGFloat  // Space between list items
    
    // Spacing before elements
    public let paragraphSpacingBefore: CGFloat  // Space before paragraphs
    public let headingSpacingBefore: CGFloat  // Space before headings
    public let listSpacingBefore: CGFloat  // Space before lists
    
    public let listBulletMargin: CGFloat
    public let listBulletTextSpacing: CGFloat
    public let indentSize: CGFloat
    
    // Bullet styling
    public let bulletSizeIncrease: CGFloat  // Points to add to bullet font size
    public let bulletWeight: PlatformFont.Weight  // Font weight for bullets
    public let bulletVerticalOffset: CGFloat  // Vertical offset to compensate for larger bullets (negative = up)
    public let bulletDiameter: CGFloat?  // Draws bullets as dots of this size in the middle of the line, instead of as characters
    
    // Cursor styling
    public let cursorHeightMultiplier: CGFloat  // Multiplier for cursor height relative to font size (e.g., 1.2)
    public let cursorVerticalOffset: CGFloat  // Vertical offset for cursor position (0 = top aligned, 0.5 = centered) 
    public let cursorYOffsetH2: CGFloat  // Additional Y offset for H2 caret (negative = up)
    public let cursorYOffsetH3: CGFloat  // Additional Y offset for H3 caret (positive = down)
    
    public init(
        lineSpacing: CGFloat,
        paragraphSpacing: CGFloat,
        headingSpacing: CGFloat,
        listSpacing: CGFloat,
        listItemSpacing: CGFloat,
        paragraphSpacingBefore: CGFloat,
        headingSpacingBefore: CGFloat,
        listSpacingBefore: CGFloat,
        listBulletMargin: CGFloat,
        listBulletTextSpacing: CGFloat,
        indentSize: CGFloat,
        bulletSizeIncrease: CGFloat,
        bulletWeight: PlatformFont.Weight,
        bulletVerticalOffset: CGFloat,
        cursorHeightMultiplier: CGFloat,
        cursorVerticalOffset: CGFloat,
        cursorYOffsetH2: CGFloat = 12.0,
        cursorYOffsetH3: CGFloat = 11.0,
        bulletDiameter: CGFloat? = nil
    ) {
        self.lineSpacing = lineSpacing
        self.paragraphSpacing = paragraphSpacing
        self.headingSpacing = headingSpacing
        self.listSpacing = listSpacing
        self.listItemSpacing = listItemSpacing
        self.paragraphSpacingBefore = paragraphSpacingBefore
        self.headingSpacingBefore = headingSpacingBefore
        self.listSpacingBefore = listSpacingBefore
        self.listBulletMargin = listBulletMargin
        self.listBulletTextSpacing = listBulletTextSpacing
        self.indentSize = indentSize
        self.bulletSizeIncrease = bulletSizeIncrease
        self.bulletWeight = bulletWeight
        self.bulletVerticalOffset = bulletVerticalOffset
        self.cursorHeightMultiplier = cursorHeightMultiplier
        self.cursorVerticalOffset = cursorVerticalOffset
        self.cursorYOffsetH2 = cursorYOffsetH2
        self.cursorYOffsetH3 = cursorYOffsetH3
        self.bulletDiameter = bulletDiameter
    }
    
    public static let `default` = SpacingTheme(
        lineSpacing: 6,  // Tighter line spacing within paragraphs
        paragraphSpacing: 6,  // Good breathing room after paragraphs
        headingSpacing: 6,  // Space after headings
        listSpacing: 10,  // Space after entire lists
        listItemSpacing: 0,  // No space between list items for clean look
        paragraphSpacingBefore: 0,  // No extra space before paragraphs by default
        headingSpacingBefore: 12,  // Space before headings for separation
        listSpacingBefore: 8,  // Space before lists
        listBulletMargin: 20,
        listBulletTextSpacing: 16,
        indentSize: 40,
        bulletSizeIncrease: 4,  // Make bullets 3pt larger
        bulletWeight: .bold,  // Medium weight for bullets
        bulletVerticalOffset: -4.0,  // Move bullets up slightly to compensate for size
        cursorHeightMultiplier: 1.2,  // Cursor height is 1.2x the font size
        cursorVerticalOffset: 0.0  // Top-aligned cursor
    )
}
