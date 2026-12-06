require 'fileutils'
require 'open3'
require 'strscan'
require 'tmpdir'
require_relative 'build_helpers'

# Writes songs into a Word file to print (./word), to hand out before an
# evening: two columns, the songs running on, their chords inline as in the
# song book, pills in grey with the name in white, which a black-and-white
# printer prints as it is and the eye tells from the words.
# The .docx is written here, part by part, and zipped with `zip`: no Word
# library to install, and nothing but the song text to get right.
module WordExport
  module_function

  # The slide of tags and links, and the alternate fingerings: screen-only,
  # like in print.html.
  SKIPPED = [BuildHelpers::ABOUT_HEADING, BuildHelpers::NOTES_HEADING].freeze
  LINK    = /\[([^\]]*)\]\([^)]*\)/
  FONT    = 'Calibri'
  SIZE    = 24 # half-points: 12pt
  HANG    = 284 # twips (5mm): a line too long for its column goes on indented

  # A chord is a pill, as in the song book: a rounded shape in the line, its
  # name in it. Shading a run can't round its corners, and is as tall as the
  # font's whole line, twice its capitals. The name is Arial Bold 9pt, whose
  # line is lower than Calibri's for capitals as tall; the pill a little
  # taller than that line, and lowered so the name sits on the baseline.
  CHORD_FONT = 'Arial'
  CHORD      = 18 # half-points: 9pt
  PILL_H     = 10.5 # pt
  PILL_PAD   = 3.5 # pt, either side of the name
  PILL_FILL  = '808080'
  ROUNDING   = 22_000 # the corners' radius, in 1/100000 of the height: the book's, .25em of 1.15em
  LOWER      = 4 # half-points (2pt)
  EMU        = 12_700 # per pt
  NARROW     = "\u202f" # either side of a pill, so it doesn't touch a word
  # Word doesn't fit a shape to its text: the pill is as wide as the name, by
  # Arial Bold's advance widths per 1000 em, ' ' to '~', read from the font
  # Word ships. Any other character counts as a wide one.
  ARIAL_BOLD = [278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556, 556,
                556, 556, 556, 556, 556, 556, 333, 333, 584, 584, 584, 611, 975, 722, 722, 722, 722, 667, 611, 778,
                722, 278, 556, 722, 611, 833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 333,
                278, 333, 584, 556, 333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889, 611, 611,
                611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584].freeze

  def write!(path, song_files)
    Dir.mktmpdir do |dir|
      parts(song_files).each do |name, xml|
        FileUtils.mkdir_p(File.join(dir, File.dirname(name)))
        File.write(File.join(dir, name), xml)
      end
      # -D: no folder entries, which Word has refused to open; -nw: the
      # brackets in [Content_Types].xml are no wildcard
      out, status = Open3.capture2e('zip', '-X', '-D', '-q', '-nw', 'out.docx', *PARTS, chdir: dir)
      raise "zip failed: #{out}" unless status.success?

      FileUtils.mv(File.join(dir, 'out.docx'), path)
    end
  end

  PARTS = %w[[Content_Types].xml _rels/.rels docProps/core.xml docProps/app.xml
             word/document.xml word/styles.xml word/settings.xml word/footer1.xml
             word/_rels/document.xml.rels].freeze

  def parts(song_files)
    songs = song_files.map { |path| File.read(path, encoding: 'UTF-8') }
    {
      '[Content_Types].xml' => CONTENT_TYPES,
      '_rels/.rels' => ROOT_RELS,
      'docProps/core.xml' => CORE,
      'docProps/app.xml' => APP,
      'word/document.xml' => document_xml(songs),
      'word/styles.xml' => styles_xml,
      'word/settings.xml' => SETTINGS,
      'word/footer1.xml' => FOOTER,
      'word/_rels/document.xml.rels' => DOC_RELS
    }
  end

  # A4 in two columns, a rule between them
  def document_xml(songs)
    body = songs.each_with_index.flat_map { |content, i| song(content, first: i.zero?) }
    section = '<w:sectPr><w:footerReference w:type="default" r:id="rId3"/>' \
              '<w:pgSz w:w="11906" w:h="16838"/>' \
              '<w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720" ' \
              'w:header="360" w:footer="360" w:gutter="0"/>' \
              '<w:cols w:num="2" w:space="340" w:sep="1"/></w:sectPr>'
    ids = 0 # every shape's own, as Word wants
    body = body.join.gsub('<wp:docPr id="0"') { %(<wp:docPr id="#{ids += 1}") }
    "#{XML}<w:document #{NS} #{DRAWING_NS}><w:body>#{body}#{section}</w:body></w:document>"
  end

  # The paragraphs of one song: its title (and artist), then each section's
  # heading and stanzas. The songs run on, every one but the first set apart
  # from the one before.
  def song(content, first:)
    title_lines, sections = BuildHelpers.song_sections(content)
    h1 = title_lines.find { |l| l.start_with?('# ') }.delete_prefix('# ').strip
    title, artist = BuildHelpers.title_and_artist(h1)

    out = [paragraph([run(title)], style: 'Heading1', before: (360 unless first),
                                   after: (120 unless artist), rule: !artist)]
    out << paragraph([run(artist)], style: 'Interpret', rule: true) if artist
    parts = sections.reject { |s| SKIPPED.include?(s[:name]) }
                    .map { |section| [section[:name], stanzas(section[:lines].drop(1))] }
    parts.each do |name, verses|
      out << paragraph([run(name)], style: 'Heading2')
      verses.each_with_index do |stanza, i|
        out.concat(stanza_paragraphs(stanza, gap: !i.zero?))
      end
    end
    out
  end

  def stanzas(lines)
    lines.join.strip.split(/\n\s*\n/).map { |s| s.lines.map(&:rstrip).join("\n") }
  end

  # A paragraph per line, each kept with the next, so that no stanza is split
  # across two columns. Not the whole song: Word moves a run of kept lines
  # that doesn't fit the rest of a column to a new page, not to the next
  # column, and every song began on a page of its own. A line too long for
  # its column goes on indented, so it reads as one. Bold, italic and
  # strikethrough may span lines.
  def stanza_paragraphs(stanza, gap:)
    lines = [[]]
    format = { bold: false, italic: false, strike: false }
    s = StringScanner.new(stanza)
    until s.eos?
      if s.scan(LINK) then lines.last << run(s[1], **format)
      elsif s.scan(BuildHelpers::CHORD_REGEX) then lines.last << chord(s[1])
      elsif s.scan(/\*\*/) then format[:bold] = !format[:bold]
      elsif s.scan(/~~/) then format[:strike] = !format[:strike]
      elsif s.scan(/_/) then format[:italic] = !format[:italic]
      elsif s.scan(/\n/) then lines << []
      else lines.last << run(s.scan(/[^\[*~_\n]+|./), **format)
      end
    end
    lines.each_with_index.map do |runs, i|
      paragraph(runs, keep_next: i < lines.size - 1, hang: true, before: (120 if gap && i.zero?))
    end
  end

  def run(text, bold: false, italic: false, strike: false)
    props = [('<w:b/><w:bCs/>' if bold), ('<w:i/><w:iCs/>' if italic), ('<w:strike/>' if strike)].join
    props = "<w:rPr>#{props}</w:rPr>" unless props.empty?
    "<w:r>#{props}<w:t xml:space=\"preserve\">#{escape(typography(text))}</w:t></w:r>"
  end

  # A pill (see PILL_H): an inline shape, the name in it in the style
  # „Akkord". An application that draws no such shapes shows the name alone.
  def chord(name)
    cx = (pill_width(name) * EMU).round
    cy = (PILL_H * EMU).round
    # The paragraph mark sets the line's height too: at the 12pt of the
    # words, it put the name below the pill's middle, cut off at its foot.
    # In the schema's order, spacing before jc: Word skipped what came after
    # an element out of place, the mark's size included.
    mark = "<w:rPr><w:rFonts w:ascii=\"#{CHORD_FONT}\" w:hAnsi=\"#{CHORD_FONT}\"/><w:sz w:val=\"#{CHORD}\"/></w:rPr>"
    text = '<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/><w:jc w:val="center"/>' \
           "#{mark}</w:pPr><w:r><w:rPr><w:rStyle w:val=\"Akkord\"/></w:rPr>" \
           "<w:t xml:space=\"preserve\">#{escape(name)}</w:t></w:r></w:p>"
    shape = '<wps:wsp><wps:cNvSpPr/><wps:spPr>' \
            "<a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"#{cx}\" cy=\"#{cy}\"/></a:xfrm>" \
            "<a:prstGeom prst=\"roundRect\"><a:avLst><a:gd name=\"adj\" fmla=\"val #{ROUNDING}\"/></a:avLst></a:prstGeom>" \
            "<a:solidFill><a:srgbClr val=\"#{PILL_FILL}\"/></a:solidFill><a:ln><a:noFill/></a:ln></wps:spPr>" \
            "<wps:txbx><w:txbxContent>#{text}</w:txbxContent></wps:txbx>" \
            "#{PILL_BODY}<a:noAutofit/></wps:bodyPr></wps:wsp>"
    drawing = '<w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">' \
              "<wp:extent cx=\"#{cx}\" cy=\"#{cy}\"/><wp:effectExtent l=\"0\" t=\"0\" r=\"0\" b=\"0\"/>" \
              '<wp:docPr id="0" name="Akkord"/><wp:cNvGraphicFramePr/><a:graphic>' \
              "<a:graphicData uri=\"#{WPS}\">#{shape}</a:graphicData></a:graphic></wp:inline></w:drawing>"
    "<w:r><w:t xml:space=\"preserve\">#{NARROW}</w:t></w:r>" \
      "<w:r><w:rPr><w:position w:val=\"-#{LOWER}\"/></w:rPr><mc:AlternateContent><mc:Choice Requires=\"wps\">#{drawing}" \
      "</mc:Choice><mc:Fallback><w:t xml:space=\"preserve\">#{escape(name)}</w:t></mc:Fallback></mc:AlternateContent></w:r>" \
      "<w:r><w:t xml:space=\"preserve\">#{NARROW}</w:t></w:r>"
  end

  # The text box's settings, all of them, as Word writes them. With fewer
  # (and wrap="none"), Word set the name some 3pt below the pill's middle,
  # cut off at its foot. Which of them it needs wasn't worked out.
  PILL_BODY = '<wps:bodyPr rot="0" spcFirstLastPara="0" vertOverflow="overflow" horzOverflow="overflow" vert="horz" ' \
              'wrap="square" lIns="0" tIns="0" rIns="0" bIns="0" numCol="1" spcCol="0" rtlCol="0" fromWordArt="0" ' \
              'anchor="ctr" anchorCtr="0" forceAA="0" compatLnSpc="1"><a:prstTxWarp prst="textNoShape"><a:avLst/></a:prstTxWarp>'.freeze

  # In pt: the name's, and room either side, at least as wide as high
  def pill_width(name)
    name_width = name.chars.sum { |c| (c.ord.between?(32, 126) && ARIAL_BOLD[c.ord - 32]) || 1000 } * CHORD / 2 / 1000.0
    [name_width + 2 * PILL_PAD, PILL_H].max
  end

  def paragraph(runs, style: nil, keep_next: false, hang: false, before: nil, after: nil, rule: false)
    props = [
      ("<w:pStyle w:val=\"#{style}\"/>" if style),
      ('<w:keepNext/>' if keep_next),
      ('<w:pBdr><w:bottom w:val="single" w:sz="6" w:space="4" w:color="BFBFBF"/></w:pBdr>' if rule),
      ("<w:spacing#{" w:before=\"#{before}\"" if before}#{" w:after=\"#{after}\"" if after}/>" if before || after),
      ("<w:ind w:left=\"#{HANG}\" w:hanging=\"#{HANG}\"/>" if hang)
    ].join
    "<w:p>#{"<w:pPr>#{props}</w:pPr>" unless props.empty?}#{runs.join}</w:p>"
  end

  # As Pandoc makes them for the song book.
  def typography(text)
    text.gsub("'", '’').gsub('...', '…')
  end

  def escape(text)
    text.encode(xml: :text)
  end

  # A chord's name white, in its pill (Akkord)
  def styles_xml
    font = "<w:rFonts w:ascii=\"#{FONT}\" w:hAnsi=\"#{FONT}\" w:eastAsia=\"#{FONT}\" w:cs=\"#{FONT}\"/>"
    size = "<w:sz w:val=\"#{SIZE}\"/><w:szCs w:val=\"#{SIZE}\"/>"
    small = '<w:sz w:val="22"/><w:szCs w:val="22"/>' # 11pt: the artist, a section's heading
    "#{XML}<w:styles #{NS}>" \
      "<w:docDefaults><w:rPrDefault><w:rPr>#{font}<w:noProof/>#{size}" \
      '<w:lang w:val="de-CH" w:eastAsia="de-CH" w:bidi="ar-SA"/></w:rPr></w:rPrDefault>' \
      '<w:pPrDefault><w:pPr><w:spacing w:after="0" w:line="259" w:lineRule="auto"/></w:pPr></w:pPrDefault>' \
      '</w:docDefaults>' \
      '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>' \
      '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/>' \
      '<w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>' \
      '<w:pPr><w:keepNext/><w:keepLines/><w:spacing w:before="0" w:after="20"/><w:outlineLvl w:val="0"/></w:pPr>' \
      "<w:rPr>#{font}<w:b/><w:bCs/><w:color w:val=\"1A1A1A\"/><w:sz w:val=\"30\"/><w:szCs w:val=\"30\"/></w:rPr></w:style>" \
      '<w:style w:type="paragraph" w:customStyle="1" w:styleId="Interpret"><w:name w:val="Interpret"/>' \
      '<w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>' \
      '<w:pPr><w:keepNext/><w:spacing w:before="0" w:after="120"/></w:pPr>' \
      "<w:rPr>#{font}<w:color w:val=\"666666\"/>#{small}</w:rPr></w:style>" \
      '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/>' \
      '<w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>' \
      '<w:pPr><w:keepNext/><w:keepLines/><w:spacing w:before="160" w:after="20"/><w:outlineLvl w:val="1"/></w:pPr>' \
      "<w:rPr>#{font}<w:b/><w:bCs/><w:color w:val=\"595959\"/>#{small}</w:rPr></w:style>" \
      '<w:style w:type="paragraph" w:styleId="Footer"><w:name w:val="footer"/><w:basedOn w:val="Normal"/>' \
      '<w:pPr><w:jc w:val="center"/></w:pPr>' \
      '<w:rPr><w:color w:val="808080"/><w:sz w:val="18"/><w:szCs w:val="18"/></w:rPr></w:style>' \
      '<w:style w:type="character" w:customStyle="1" w:styleId="Akkord"><w:name w:val="Akkord"/><w:qFormat/>' \
      "<w:rPr><w:rFonts w:ascii=\"#{CHORD_FONT}\" w:hAnsi=\"#{CHORD_FONT}\" w:cs=\"#{CHORD_FONT}\"/>" \
      "<w:b/><w:bCs/><w:color w:val=\"FFFFFF\"/><w:sz w:val=\"#{CHORD}\"/><w:szCs w:val=\"#{CHORD}\"/></w:rPr></w:style>" \
      '</w:styles>'
  end

  XML = %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n).freeze
  NS  = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" ' \
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'.freeze
  # For the chords' pills: a Word 2010 shape, in markup-compatibility's wrapper
  WPS = 'http://schemas.microsoft.com/office/word/2010/wordprocessingShape'.freeze
  DRAWING_NS = 'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" ' \
               'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" ' \
               "xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:wps=\"#{WPS}\"".freeze
  OFFICE = 'http://schemas.openxmlformats.org/officeDocument/2006'.freeze
  PACKAGE = 'http://schemas.openxmlformats.org/package/2006'.freeze

  # The page number, centred at the foot of every page.
  FOOTER = "#{XML}<w:ftr #{NS}><w:p><w:pPr><w:pStyle w:val=\"Footer\"/></w:pPr>" \
           '<w:r><w:fldChar w:fldCharType="begin"/></w:r>' \
           '<w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r>' \
           '<w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>1</w:t></w:r>' \
           '<w:r><w:fldChar w:fldCharType="end"/></w:r></w:p></w:ftr>'.freeze

  # No red squiggles under the Mundart.
  SETTINGS = "#{XML}<w:settings #{NS}><w:hideSpellingErrors/><w:hideGrammaticalErrors/>" \
             '<w:defaultTabStop w:val="708"/><w:characterSpacingControl w:val="doNotCompress"/>' \
             '<w:compat><w:compatSetting w:name="compatibilityMode" ' \
             'w:uri="http://schemas.microsoft.com/office/word" w:val="15"/></w:compat></w:settings>'.freeze

  CONTENT_TYPES = "#{XML}<Types xmlns=\"#{PACKAGE}/content-types\">" \
                  "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" \
                  '<Default Extension="xml" ContentType="application/xml"/>' \
                  '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>' \
                  '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>' \
                  '<Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/>' \
                  '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>' \
                  '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>' \
                  '<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>' \
                  '</Types>'.freeze

  ROOT_RELS = "#{XML}<Relationships xmlns=\"#{PACKAGE}/relationships\">" \
              "<Relationship Id=\"rId1\" Type=\"#{OFFICE}/relationships/officeDocument\" Target=\"word/document.xml\"/>" \
              "<Relationship Id=\"rId2\" Type=\"#{PACKAGE}/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/>" \
              "<Relationship Id=\"rId3\" Type=\"#{OFFICE}/relationships/extended-properties\" Target=\"docProps/app.xml\"/>" \
              '</Relationships>'.freeze

  DOC_RELS = "#{XML}<Relationships xmlns=\"#{PACKAGE}/relationships\">" \
             "<Relationship Id=\"rId1\" Type=\"#{OFFICE}/relationships/styles\" Target=\"styles.xml\"/>" \
             "<Relationship Id=\"rId2\" Type=\"#{OFFICE}/relationships/settings\" Target=\"settings.xml\"/>" \
             "<Relationship Id=\"rId3\" Type=\"#{OFFICE}/relationships/footer\" Target=\"footer1.xml\"/>" \
             '</Relationships>'.freeze

  CORE = "#{XML}<cp:coreProperties xmlns:cp=\"#{PACKAGE}/metadata/core-properties\" " \
         'xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:language>de-CH</dc:language></cp:coreProperties>'.freeze

  APP = "#{XML}<Properties xmlns=\"#{OFFICE}/extended-properties\">" \
        '<Application>Microsoft Office Word</Application></Properties>'.freeze
end
