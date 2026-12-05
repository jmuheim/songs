require 'nokogiri'
require 'json'
require 'open3'
require 'uri'
require 'digest'

module BuildHelpers
  module_function

  CHORD_REGEX = /\[([A-Z][^\]]*)\](?!\()/
  STYLE_DIR   = File.expand_path('../style', __dir__)

  FRONTMATTER = <<~MD
    ---
    title:  Liedli 🔥🎶🌛
    author: 😊 Lieblings-Lieder ❤️
    lang:   de-CH
    ---
  MD

  def validate_song!(path, content)
    name = File.basename(path)
    errors = []

    errors << "must be valid UTF-8"               unless content.valid_encoding?
    errors << "must not have Windows line endings" if content.include?("\r\n")

    h1s = content.lines.select { |l| l.start_with?('# ') }
    errors << "must have exactly one H1 (found #{h1s.size})" unless h1s.size == 1

    h2s = content.lines.select { |l| l.start_with?('## ') }
    errors << "must have at least one H2 section (found #{h2s.size})" if h2s.empty?

    if h2s.any?
      title, = song_sections(content)
      stray = title.drop(1).reject { |l| l.strip.empty? }
      errors << "has content between the H1 and the first H2 — move it into \"#{ABOUT_HEADING}\": #{stray.map(&:strip).inspect}" unless stray.empty?
    end

    opens, closes = content.count('['), content.count(']')
    errors << "has mismatched brackets (#{opens} [ vs #{closes} ])" unless opens == closes

    bad_chords = content.scan(/\[([^\]]+)\](?!\()/).flatten
      .select { |c| c.match?(/^[A-Z]/) && c.include?(' ') }
    errors << "has chord names with spaces: #{bad_chords.inspect}" unless bad_chords.empty?

    by_category = song_tags(content).group_by { |(cat, _)| cat }
    errors << "is missing a Sprache tag in its \"#{ABOUT_HEADING}\" section"   if (by_category['Sprache']   || []).empty?
    errors << "is missing a Genre tag in its \"#{ABOUT_HEADING}\" section"     if (by_category['Genre']     || []).empty?
    errors << "is missing a Gastgeber tag in its \"#{ABOUT_HEADING}\" section" if (by_category['Gastgeber'] || []).empty?

    return if errors.empty?
    abort "#{name}: #{errors.join('; ')}"
  end

  def transform_chords(text)
    text.gsub(CHORD_REGEX) { "`#{$1}`{.#{$1[0].downcase}}" }
  end

  # The heading every song opens on: its Sprache/Genre tags and resource links,
  # authored directly in this shape in the source file (see song file format
  # in CLAUDE.md) rather than assembled from separate sections at build time.
  ABOUT_HEADING = 'Infos über das Lied'

  # A song's tags live as "- Sprache: X" / "- Genre: Y, Z" / "- Gastgeber: X, Y"
  # list items in its ABOUT_HEADING section (one category per list item; everything
  # else there — a Capo note, resource links — is not a tag and is skipped).
  # Returns [category, value] pairs in order, [] when there is no such
  # section. Sprache carries one value per list item; Genre and Gastgeber may
  # name several on one line, comma-separated, and are split here into one
  # pair per value so every downstream consumer (grouping by category, the TOC
  # filter) sees the same flat shape regardless of category. The category is
  # exactly what was written, not inferred from a fixed vocabulary — so a
  # language, genre or host value this book hasn't seen before is still
  # classified correctly, and the About slide can't disagree with the filter
  # controls about what something is.
  def song_tags(content)
    lines = content.lines
    start = lines.index { |l| l.match?(/\A##\s+#{Regexp.escape(ABOUT_HEADING)}\s*\z/i) }
    return [] unless start

    lines[(start + 1)..].each_with_object([]) do |line, tags|
      break tags if line.start_with?('## ')
      m = line.match(/\A\s*[-*]\s+(Sprache|Genre|Gastgeber):\s*(.+?)\s*\z/i)
      next unless m

      category = m[1].downcase == 'sprache' ? 'Sprache' : (m[1].downcase == 'genre' ? 'Genre' : 'Gastgeber')
      if category == 'Genre' || category == 'Gastgeber'
        m[2].split(',').each { |value| tags << [category, value.strip] }
      else
        tags << [category, m[2]]
      end
    end
  end

  # Splits a song's markdown into its leading title lines and an ordered list
  # of `## `-delimited sections ({name:, lines:}, lines including the heading
  # itself) — the shape merge_about_section needs to pull sections out by name
  # and reassemble the rest in their original order, and validate_song! needs
  # to check nothing but the H1 sits ahead of the first H2.
  def song_sections(content)
    # Without a trailing newline, the file's last line carries no "\n" of its own, so when
    # merge_about_section relocates that section its line-terminator goes missing too —
    # swallowing the blank line before whatever section follows.
    content += "\n" unless content.end_with?("\n")
    lines = content.lines
    first_h2 = lines.index { |l| l.start_with?('## ') } || lines.size
    title = lines[0...first_h2]

    sections = []
    lines[first_h2..].each do |line|
      if (m = line.match(/\A##\s+(.+?)\s*\z/))
        sections << { name: m[1], lines: [line] }
      else
        sections.last[:lines] << line
      end
    end
    [title, sections]
  end

  # The optional section of alternate chord fingerings, riffs and playing
  # notes. Its heading is never shown: merge_about_section drops it.
  NOTES_HEADING = 'Spielhinweise'

  # Splices a song's `## Spielhinweise` (NOTES_HEADING) into its
  # ABOUT_HEADING section — which already carries the song's tags and resource
  # links as authored in the source file — so every song opens on one slide
  # instead of scattering the same information across two.
  def merge_about_section(content)
    title, sections = song_sections(content)
    about        = sections.find { |s| s[:name] == ABOUT_HEADING }
    instructions = sections.find { |s| s[:name] == NOTES_HEADING }
    return content unless about

    rest = sections - [about, instructions].compact

    merged = about[:lines].dup
    if instructions
      body = instructions[:lines].drop(1).drop_while { |l| l.strip.empty? }
      merged << "\n" unless merged.last.strip.empty?
      merged += body
    end
    merged << "\n" unless merged.last.strip.empty? # a blank line before whatever section follows, or at EOF

    (title + merged + rest.flat_map { |s| s[:lines] }).join
  end

  def wrap_slide_content(html)
    doc = Nokogiri::HTML(html)
    doc.css('section[id], section[class]').each do |section|
      children = section.children.to_a
      wrapper = Nokogiri::XML::Node.new('div', doc)
      wrapper['class'] = 'slide-content'
      section.add_child(wrapper)
      children.each { |child| wrapper.add_child(child) }
    end
    doc.to_html
  end

  # Pandoc gives the deck's own title slide `id="title-slide"` and nothing
  # else. reveal.js's Location plugin builds the URL hash from the current
  # slide's id (getHash), so once that slide had been shown, reloading or
  # copying the URL never landed on a plain index.html again — it came back
  # as ".../#/title-slide". Swap the id for a class instead, so the slide
  # falls back to the bare "/" hash like any other id-less slide. A bare
  # "title-slide" class would collide with the one Pandoc already stamps on
  # every level-1 section (each song's own title slide), hence
  # "deck-title-slide". Run this before anything else in the pipeline, so
  # every later step (and every CSS/JS selector) only ever sees the class.
  # Idempotent: a no-op once the id is already gone.
  # See decisions/2026-10-05-title-slide-id-replaced-with-a-class.md.
  def rename_title_slide_id(html)
    html.sub('<section id="title-slide"', '<section class="deck-title-slide"')
  end

  # Each song's own title slide is a `section.level1 h1` (the top of its
  # `.stack`, distinct from the deck's own title-slide cover
  # (`section.deck-title-slide`), which carries no `level1` class and so
  # never matches here). Its H1 text is "Title - Artist"
  # once the source file uses that shape; split the artist out into its own
  # `<p class="song-artist">` right after the <h1> so CSS can size/colour it
  # apart from the title. A song with no " - " (an untitled-artist song, or
  # the Einleitung) is left as a bare <h1>. Must run before wrap_slide_content,
  # so the new <p> still lands inside the same .slide-content div as the <h1>.
  def split_song_artist(html)
    doc = Nokogiri::HTML(html)
    doc.css('section.level1 > h1').each do |h1|
      title, artist = title_and_artist(h1.text)
      next unless artist

      h1.content = title
      p = Nokogiri::XML::Node.new('p', doc)
      p['class'] = 'song-artist'
      p.content = artist
      h1.add_next_sibling(p)
    end
    doc.to_html
  end

  # A song's H1 is "Title - Artist", or just "Title" when there is nobody to
  # credit (see song file format in CLAUDE.md). Returns [title, artist], the
  # artist nil for a bare title.
  def title_and_artist(h1)
    title, sep, artist = h1.rpartition(' - ')
    sep.empty? ? [h1, nil] : [title, artist]
  end

  TOC_HEADING = 'Inhaltsverzeichnis'

  # Carries the per-song tags (parsed from each ABOUT_HEADING section with song_tags,
  # one array of [category, value] pairs per song in the same order the TOC lists
  # them) into the TOC so toc-filter.js can filter it: a `data-sprache`/`data-genre`/
  # `data-gastgeber` attribute on each song's <li> and a <fieldset id="toc-filter">
  # with one <select> each for Sprache/Genre (single-choice, AND'd together),
  # a checkbox group for Gastgeber (any number of hosts can be checked at
  # once, OR'd together — a song usually has just one host, but showing songs
  # for *either* of two checked hosts is more useful than forcing one at a
  # time), and a reset button („Zurücksetzen (12)", with how many songs the list
  # shows) at the top of #TOC. The first <li> is the
  # Introduction — it has no song behind it, so it is skipped. See
  # decisions/2026-10-05-gastgeber-filter-uses-checkboxes-not-a-select.md.
  # The list also gets a heading, TOC_HEADING, for a screen reader alone.
  def inject_toc_filter(html, tags:)
    doc = Nokogiri::HTML(html)
    toc = doc.at_css('section#TOC')
    return html unless toc

    list = toc.at_css('nav ul')
    return html unless list

    # The Introduction isn't a song and carries no tags — drop it from the
    # TOC entirely (it stays reachable as the deck's first slide) rather than
    # just excluding it from the filter, so `tags[i]` lines up with the
    # remaining <li>s by plain order.
    list.at_css('li')&.remove
    list.name = 'ol'

    # The one slide Pandoc gives no heading. A screen reader's focus goes to
    # each new slide's heading (screen-reader.js), so the table of contents
    # gets one too, for it alone: whoever sees the list knows what it is.
    heading = Nokogiri::XML::Node.new('h1', doc)
    heading['class'] = 'visually-hidden'
    heading.content = TOC_HEADING
    toc.prepend_child(heading)

    list.css('li').each_with_index do |li, i|
      song = Array(tags[i]).map { |(cat, val)| [cat, val.to_s.strip] }.reject { |(_, val)| val.empty? }
      by_category = song.group_by { |(cat, _)| cat }
      li['data-sprache']   = by_category['Sprache'].map   { |(_, v)| v }.join(',') if by_category['Sprache']
      li['data-genre']     = by_category['Genre'].map     { |(_, v)| v }.join(',') if by_category['Genre']
      li['data-gastgeber'] = by_category['Gastgeber'].map { |(_, v)| v }.join(',') if by_category['Gastgeber']
      # The song's slug, from the entry's own link (Pandoc's "#/<slug>"): the
      # same id its title slide carries, so the two wish buttons share it.
      # Decoded: Pandoc percent-encodes the link („ü" as "%C3%BC"), not the
      # id. Undecoded, a song with an umlaut had two slugs, and its TOC star
      # never got a place on the playlist.
      link = li.at_css('a[href^="#/"]')
      lang = song_lang(tags[i])
      link['lang'] = lang if link && lang # the song's title, in its language (inject_song_languages)
      li.add_child(wish_button(doc, song: URI.decode_uri_component(link['href'].delete_prefix('#/')))) if link
    end

    all_pairs = tags.flat_map { |song| Array(song) }.map { |(cat, val)| [cat, val.to_s.strip] }.reject { |(_, val)| val.empty? }
    return doc.to_html if all_pairs.empty?

    sprachen   = all_pairs.select { |(cat, _)| cat == 'Sprache'   }.map { |(_, v)| v }.uniq.sort
    genres     = all_pairs.select { |(cat, _)| cat == 'Genre'     }.map { |(_, v)| v }.uniq.sort
    gastgeber  = all_pairs.select { |(cat, _)| cat == 'Gastgeber' }.map { |(_, v)| v }.uniq.sort

    fieldset = Nokogiri::XML::Node.new('fieldset', doc)
    fieldset['id'] = 'toc-filter'
    legend = Nokogiri::XML::Node.new('legend', doc)
    # The categories (Sprache/Genre/Gastgeber) next to their controls already
    # say what's being filtered; "Filter" itself only needs to reach a screen
    # reader.
    legend['class'] = 'visually-hidden'
    legend.content = 'Filter'
    fieldset.add_child(legend)
    fieldset.add_child(toc_filter_select(doc, id: 'toc-filter-sprache', label: 'Sprache', options: sprachen)) unless sprachen.empty?
    fieldset.add_child(toc_filter_select(doc, id: 'toc-filter-genre', label: 'Genre', options: genres)) unless genres.empty?
    fieldset.add_child(toc_filter_gastgeber_button(doc)) unless gastgeber.empty?
    fieldset.add_child(toc_filter_reset_button(doc, songs: list.css('li').size))

    heading.add_next_sibling(fieldset)
    # The Gastgeber live in a dialog of their own, outside the slides: it is
    # opened from any slide (a host logging in on a song), and reveal.js keeps
    # every slide but the current one inert.
    doc.at_css('body')&.add_child(toc_filter_gastgeber_dialog(doc, options: gastgeber)) unless gastgeber.empty?

    empty_message = Nokogiri::XML::Node.new('p', doc)
    empty_message['id'] = 'toc-filter-empty'
    empty_message['class'] = 'toc-hidden'
    empty_message.content = 'Keine Ergebnisse, bitte Filter anpassen'
    list.add_next_sibling(empty_message)

    doc.to_html
  end

  # A song's language, for a screen reader to pick its voice by: from its
  # Sprache tag, where that is another than the page's (`lang: de-CH`, the
  # song book's own words). Deutsch and Mundart are the page's: no screen
  # reader has a voice for Swiss German (gsw), and a German one reads Mundart
  # better than any other. „Andere" names none. See
  # decisions/2026-12-02-a-song-speaks-its-own-language.md.
  SONG_LANGUAGES = { 'Englisch' => 'en', 'Italienisch' => 'it', 'Spanisch' => 'es' }.freeze

  def song_lang(tags)
    sprache = Array(tags).find { |(cat, _)| cat == 'Sprache' }
    SONG_LANGUAGES[sprache&.last.to_s.strip]
  end

  # Puts a song's language (song_lang, tags in the order of the songs) on what
  # is the song's own: its title and its lyrics, not the song book's words
  # around them (the sub-slides' headings, „Danach:", „Ende des Lieds", the
  # ABOUT_HEADING slide), or a screen reader would read „Refrain" in English.
  # After split_song_artist, so the title alone, and before
  # inject_next_line_previews, so a preview's copy of a line takes it along
  # (first_line). The table of contents' entries get it in inject_toc_filter.
  def inject_song_languages(html, tags:)
    doc = Nokogiri::HTML(html)
    song_stacks(doc).each_with_index do |stack, i|
      lang = song_lang(tags[i]) or next
      title = stack.at_css('> section.level1 > h1')
      title['lang'] = lang if title
      sung_slides(stack).each do |slide|
        slide.element_children.each { |block| block['lang'] = lang unless block.name.match?(/\Ah\d\z/) }
      end
    end
    doc.to_html
  end

  NEXT_LINE_LABEL     = 'Danach:'
  NEXT_LINE_SEPARATOR = ' - '
  NEXT_LINE_MORE      = '...'
  NEXT_LINE_END       = 'Ende des Lieds'

  # Whoever scrolls a song is often a beat late, so every sub-slide of a song
  # that is sung ends on a preview of what comes next: NEXT_LINE_LABEL, the
  # next sub-slide's heading and its first line ("Danach: Strophe 1 - [D] Words
  # are flowing out [Bm]..."), or NEXT_LINE_END on the song's last one. A `<p class="next-line">` appended to each such `section.level2`,
  # so must run before wrap_slide_content — it then sits in .slide-content,
  # below the lyrics, and slide-zoom.js fits it together with them — and before
  # chord_buttons, which turns its chords into buttons with the rest. Neither
  # the song's own title slide (level1) nor its ABOUT_HEADING slide gets one:
  # nothing is sung there yet. The first stack is the Introduction, which is no
  # song (the same by-order skip inject_toc_filter does). See
  # decisions/2026-10-28-each-song-slide-previews-the-next-line.md.
  def inject_next_line_previews(html)
    doc = Nokogiri::HTML(html)
    song_stacks(doc).each do |stack|
      slides = sung_slides(stack)
      slides.each_with_index do |slide, i|
        preview = Nokogiri::XML::Node.new('p', doc)
        preview['class'] = 'next-line'
        if (upcoming = slides[i + 1])
          preview.add_child(Nokogiri::XML::Text.new("#{NEXT_LINE_LABEL} ", doc))
          heading = Nokogiri::XML::Node.new('span', doc)
          heading['class'] = 'next-line-section'
          heading.content = upcoming.at_css('h2')&.text.to_s.strip
          preview.add_child(heading)
          line = first_line(upcoming)
          preview.add_child(Nokogiri::XML::Text.new(NEXT_LINE_SEPARATOR, doc)) unless line.empty?
          line.each { |node| preview.add_child(node) }
          preview.add_child(Nokogiri::XML::Text.new(NEXT_LINE_MORE, doc))
        else
          preview['class'] = 'next-line next-line-end'
          preview.content = NEXT_LINE_END
        end
        slide.add_child(preview)
      end
    end
    doc.to_html
  end

  # The stacks of the songs: every stack with a title slide but the first,
  # the Introduction, which is no song (skipped by order, as inject_toc_filter
  # does)
  def song_stacks(doc)
    doc.css('.slides > section').select { |s| s.at_css('> section.level1') }.drop(1)
  end

  # A song's sub-slides that are sung: all but its ABOUT_HEADING slide
  def sung_slides(stack)
    stack.css('> section.level2').reject { |slide| slide.at_css('> h2')&.text&.strip == ABOUT_HEADING }
  end

  # The playlist's way on, while it runs (its dialog's „Playlist starten"):
  # on each song's last sub-slide, after its „Ende des Lieds", a button that
  # takes whoever may navigate (the scroller, or anyone not following) to the
  # next song on the playlist, or, once it is through, to what its dialog
  # says comes after it (body-controls.html works it out, fills in its title
  # and shows it; while no playlist runs it stays hidden). Before it, as
  # hidden, „Playlist fertig", which the script shows where the list runs
  # out, and after it „Zum Inhaltsverzeichnis", the way on where the
  # playlist ends there. After inject_next_line_previews and before
  # wrap_slide_content, so they land in .slide-content below the preview,
  # and slide-zoom.js fits them with the slide once they show. See
  # decisions/2026-11-26-the-hosts-playlist-and-the-next-song-button.md,
  # decisions/2026-12-01-the-playlist-dialog-lists-the-songs-to-order-them.md
  # and decisions/2026-12-05-a-playlist-runs-once-it-is-started.md.
  NEXT_SONG_LABEL = 'Nächstes Lied:'
  PLAYLIST_DONE = 'Playlist fertig'
  PLAYLIST_TOC = 'Zum Inhaltsverzeichnis'

  def inject_next_song_buttons(html)
    doc = Nokogiri::HTML(html)
    song_stacks(doc).each do |stack|
      last = sung_slides(stack).last
      next unless last

      done = Nokogiri::XML::Node.new('p', doc)
      done['class'] = 'playlist-done'
      done['hidden'] = ''
      done.add_child(icon(doc, 'confetti'))
      done.add_child(Nokogiri::XML::Text.new(" #{PLAYLIST_DONE}", doc))
      last.add_child(done)

      button = Nokogiri::XML::Node.new('button', doc)
      button['type'] = 'button'
      button['class'] = 'playlist-next'
      button['hidden'] = ''
      button.add_child(icon(doc, 'player-skip-forward'))
      button.add_child(Nokogiri::XML::Text.new(" #{NEXT_SONG_LABEL} «", doc))
      title = Nokogiri::XML::Node.new('span', doc)
      title['class'] = 'playlist-next-title'
      button.add_child(title)
      button.add_child(Nokogiri::XML::Text.new('»', doc))
      last.add_child(button)

      toc = Nokogiri::XML::Node.new('button', doc)
      toc['type'] = 'button'
      toc['class'] = 'playlist-toc'
      toc['hidden'] = ''
      toc.add_child(icon(doc, 'book'))
      toc.add_child(Nokogiri::XML::Text.new(" #{PLAYLIST_TOC}", doc))
      last.add_child(toc)
    end
    doc.to_html
  end

  # A copy of a slide's first line: its first block after the heading, up to
  # the first <br> (markdown+hard_line_breaks makes every source line break
  # one). Pandoc's own soft wraps become plain spaces. A line in the song's
  # language (inject_song_languages) comes in a span that says so.
  def first_line(slide)
    block = slide.element_children.find { |el| !el.name.match?(/\Ah\d\z/) }
    return [] unless block

    lang = block['lang']
    block = block.at_css('li') || block if %w[ul ol].include?(block.name)
    line = Nokogiri::XML::Node.new('span', slide.document)
    if block.name == 'pre'
      line.content = block.text.lines.first.to_s
    else
      block.children.take_while { |n| n.name != 'br' }.each { |n| line.add_child(n.dup) }
    end
    line.xpath('.//text()').each { |t| t.content = t.content.gsub(/\s+/, ' ') }
    line.children.first.content = line.children.first.content.lstrip if line.children.first&.text?
    line.children.last.content  = line.children.last.content.rstrip  if line.children.last&.text?
    line.children.each { |n| n.remove if n.text? && n.content.empty? }
    return line.children.to_a unless lang && line.children.any?

    line['lang'] = lang
    [line]
  end

  # A chord is a real <button> around Pandoc's `<code class="a">Am</code>`
  # (transform_chords): the <code> keeps its coloured pill (and stays all
  # print.html has), the button makes it pressable — focusable, Enter and Space
  # natively — and chords.js opens its fingering on the click. Only the classes
  # chords.js knows a fingering colour for (a–g, and x for a percussive hit).
  # See decisions/2026-10-28-chords-are-real-button-elements.md. A screen
  # reader hears its name in English (spoken_chord), as the book writes it:
  # „Am" read out was „am", and „E" „grosses E".
  def chord_buttons(html)
    doc = Nokogiri::HTML(html)
    doc.css('.slides section code[class]').each do |code|
      next unless code['class'].match?(/\A[a-gx]\z/)

      button = Nokogiri::XML::Node.new('button', doc)
      button['type'] = 'button'
      button['class'] = 'chord'
      button['lang'] = 'en'
      button['aria-label'] = spoken_chord(code.text)
      code.add_next_sibling(button)
      button.add_child(code)
    end
    doc.to_html
  end

  CHORD_NUMBERS = { '2' => 'two', '4' => 'four', '5' => 'five', '6' => 'six', '7' => 'seven',
                    '9' => 'nine', '11' => 'eleven', '13' => 'thirteen' }.freeze

  # A chord's name as an English speaker says it: „Am" → „A minor", „F#m" →
  # „F sharp minor", „Bb" → „B flat major", „Am/E" → „A minor over E",
  # „Gsus4" → „G sus four", „Cmaj7" and „CM7" → „C major seven". International
  # names, like the book's: B is B, not H. One it can't read whole is left as
  # it is written.
  def spoken_chord(name)
    return 'percussive hit' if name.casecmp?('X')

    chord, bass = name.split('/', 2)
    root = chord.match(/\A([A-G])([#b]?)(.*)\z/) or return name
    words = [spoken_note(root[1], root[2])]
    rest = root[3]
    words << 'major' if rest.empty?
    until rest.empty?
      part = rest.match(/\A(?:(maj|M)(\d*)|(m)|(sus)(\d*)|(add)(\d+)|(dim)|(aug|\+)|(\d+))/) or return name
      if part[1] then words << 'major' << CHORD_NUMBERS[part[2]]
      elsif part[3] then words << 'minor'
      elsif part[4] then words << 'sus' << CHORD_NUMBERS[part[5].empty? ? '4' : part[5]]
      elsif part[6] then words << 'add' << CHORD_NUMBERS[part[7]]
      elsif part[8] then words << 'diminished'
      elsif part[9] then words << 'augmented'
      else words << CHORD_NUMBERS[part[10]]
      end
      return name if words.last.nil? && !(part[1] && part[2].empty?)
      rest = part.post_match
    end
    if bass
      note = bass.match(/\A([A-G])([#b]?)\z/) or return name
      words << 'over' << spoken_note(note[1], note[2])
    end
    words.compact.join(' ')
  end

  def spoken_note(letter, accidental)
    { '#' => "#{letter} sharp", 'b' => "#{letter} flat" }.fetch(accidental, letter)
  end

  def toc_filter_select(doc, id:, label:, options:)
    wrapper = Nokogiri::XML::Node.new('div', doc)
    wrapper['class'] = 'toc-filter-field'
    lbl = Nokogiri::XML::Node.new('label', doc)
    lbl['for'] = id
    lbl.content = label
    select = Nokogiri::XML::Node.new('select', doc)
    select['id'] = id
    all_option = Nokogiri::XML::Node.new('option', doc)
    all_option['value'] = ''
    all_option.content = 'Alle'
    select.add_child(all_option)
    options.each do |opt|
      option = Nokogiri::XML::Node.new('option', doc)
      option['value'] = opt
      option.content = opt
      select.add_child(option)
    end
    wrapper.add_child(lbl)
    wrapper.add_child(select)
    wrapper
  end

  # The bar's one control for Gastgeber: a button that opens the dialog below
  # and names the selection (toc-filter.js keeps the name current). A row of
  # checkboxes did not fit the bar, whose width is all the screen has, once a
  # book names more than two or three hosts.
  def toc_filter_gastgeber_button(doc)
    button = Nokogiri::XML::Node.new('button', doc)
    button['type'] = 'button'
    button['id'] = 'toc-filter-gastgeber-open'
    button['aria-haspopup'] = 'dialog'
    button.add_child(Nokogiri::XML::Text.new('Lieder von: ', doc))
    selection = Nokogiri::XML::Node.new('span', doc)
    selection['class'] = 'toc-filter-selection'
    selection.content = 'Alle'
    button.add_child(selection)
    button
  end

  # „Zurücksetzen", with how many songs the list shows: „Zurücksetzen (12)",
  # „12 Lieder" for a screen reader. As built nothing is filtered, so it has
  # nothing to reset and is disabled; toc-filter.js keeps both current.
  def toc_filter_reset_button(doc, songs:)
    button = Nokogiri::XML::Node.new('button', doc)
    button['type'] = 'button'
    button['id'] = 'toc-filter-reset'
    button['disabled'] = ''
    button.add_child(Nokogiri::XML::Text.new('Zurücksetzen (', doc))
    count = Nokogiri::XML::Node.new('span', doc)
    count['class'] = 'toc-filter-count'
    count.content = songs.to_s
    button.add_child(count)
    noun = Nokogiri::XML::Node.new('span', doc)
    noun['class'] = 'visually-hidden toc-filter-noun'
    noun.content = songs == 1 ? ' Lied' : ' Lieder'
    button.add_child(noun)
    button.add_child(Nokogiri::XML::Text.new(')', doc))
    button
  end

  # The Gastgeber, as checkboxes in a dialog of their own — a category where
  # more than one value can be active at once, unlike toc_filter_select's
  # single-choice <select> (see
  # decisions/2026-10-05-gastgeber-filter-uses-checkboxes-not-a-select.md).
  # Everyone can open it: outside a session it is a filter of one's own, in a
  # session the host says whose songs the evening has, and the guests see it
  # (toc-filter.js sets the text and the checkboxes' state). The dialog's title
  # names the group. Each checkbox carries `id` solely so its <label for> can
  # target it; the value, not the id, is what toc-filter.js reads.
  def toc_filter_gastgeber_dialog(doc, options:)
    dialog = Nokogiri::XML::Node.new('dialog', doc)
    dialog['id'] = 'gastgeber-modal'
    dialog['class'] = 'overlay-modal'
    dialog['aria-labelledby'] = 'gastgeber-title'
    box = Nokogiri::XML::Node.new('div', doc)
    box['class'] = 'modal-box'
    dialog.add_child(box)
    title = Nokogiri::XML::Node.new('h2', doc)
    title['id'] = 'gastgeber-title'
    title['tabindex'] = '-1'
    title['autofocus'] = 'autofocus'
    title.content = 'Lieder von'
    box.add_child(title)
    info = Nokogiri::XML::Node.new('p', doc)
    info['id'] = 'gastgeber-info'
    info.content = 'Zeigt nur Lieder dieser Gastgeber.'
    box.add_child(info)
    group = Nokogiri::XML::Node.new('div', doc)
    group['class'] = 'toc-filter-checkboxes'
    group['role'] = 'group'
    group['aria-labelledby'] = 'gastgeber-title'
    box.add_child(group)
    options.each_with_index do |opt, i|
      checkbox_id = "toc-filter-gastgeber-#{i}"
      lbl = Nokogiri::XML::Node.new('label', doc)
      lbl['for'] = checkbox_id
      checkbox = Nokogiri::XML::Node.new('input', doc)
      checkbox['type'] = 'checkbox'
      checkbox['id'] = checkbox_id
      checkbox['class'] = 'toc-filter-gastgeber'
      checkbox['value'] = opt
      checkbox['checked'] = 'checked' # every host, until it is narrowed down
      lbl.add_child(checkbox)
      lbl.add_child(Nokogiri::XML::Text.new(opt, doc))
      group.add_child(lbl)
    end
    ok = Nokogiri::XML::Node.new('button', doc)
    ok['type'] = 'button'
    ok['id'] = 'gastgeber-ok'
    ok.content = 'OK'
    box.add_child(ok)
    dialog
  end

  # An icon from the sprite (style/icons/icons.svg, which post_process_index
  # puts at the start of <body>), drawn in the text's colour (.icon,
  # shared.css): for the eye alone, the words beside it say what it is. The
  # song book's own controls wear these, not emoji, which every platform
  # draws in colours and a style of its own. See
  # decisions/2026-12-02-the-controls-wear-svg-icons-not-emoji.md.
  def icon(doc, name)
    svg = Nokogiri::XML::Node.new('svg', doc)
    svg['class'] = 'icon'
    svg['aria-hidden'] = 'true'
    use = Nokogiri::XML::Node.new('use', doc)
    use['href'] = "#icon-#{name}"
    svg.add_child(use)
    svg
  end

  # A song's ❤️: in a session, a guest's wish to sing it (style/wishes.js
  # toggles it, body-controls.html carries it to the room), with the count of
  # devices in the session that wish it. The slug (`data-song`) is what the
  # room agrees on, and the same button stands in the table of contents and
  # on the song's title slide (inject_song_wishes). The count is for the eye;
  # the hidden label is what a screen reader hears, kept current by wishes.js.
  # Outside a session, wishes.js makes it a ⭐, the song's place on the
  # device's own playlist. See
  # decisions/2026-11-11-guests-wish-for-songs-with-a-heart-counted-per-session.md
  # and decisions/2026-12-01-every-device-has-a-playlist-of-its-own.md.
  WISH_LABEL = 'Lied wünschen'

  def wish_button(doc, song:)
    button = Nokogiri::XML::Node.new('button', doc)
    button['type'] = 'button'
    button['class'] = 'song-wish'
    button['data-song'] = song
    button['aria-pressed'] = 'false'
    # In a span of its own, which gives the button its baseline as the emoji
    # did: as its first item, the icon itself moved the line on a title slide
    heart = Nokogiri::XML::Node.new('span', doc)
    heart['class'] = 'song-wish-heart'
    heart.add_child(icon(doc, 'heart'))
    button.add_child(heart)
    count = Nokogiri::XML::Node.new('span', doc)
    count['class'] = 'song-wish-count'
    count['aria-hidden'] = 'true'
    button.add_child(count)
    label = Nokogiri::XML::Node.new('span', doc)
    label['class'] = 'visually-hidden'
    label.content = WISH_LABEL
    button.add_child(label)
    button
  end

  # The same ❤️ as in the table of contents, on each song's own title slide
  # (`section.level1`, whose id is the slug), so a wish can be made from the
  # song itself. The first stack is the Introduction, no song (skipped by
  # order like in inject_toc_filter). Before wrap_slide_content, so the button
  # lands in .slide-content with the title — hidden, it has no client rects
  # and leaves slide-zoom.js's widest-line measure alone.
  def inject_song_wishes(html)
    doc = Nokogiri::HTML(html)
    song_stacks(doc).each do |stack|
      title = stack.at_css('> section.level1')
      title.add_child(wish_button(doc, song: title['id'])) if title['id']
    end
    doc.to_html
  end

  # A song's ABOUT_HEADING section (its tags, resource links and alternate
  # fingerings, merge_about_section) is no sub-slide but a dialog of its own,
  # opened by ℹ️ on the song's title slide, beside its ❤️: nobody need page
  # past it to the song, nor a live scroll take the room there. The dialog
  # goes to the end of <body>, like the „Lieder von" one: reveal.js keeps
  # every slide but the current one inert, and a follower's deck moves on
  # while it is open. body-controls.html opens and closes it; chords.js finds
  # a song's own fingerings in it by the button's aria-controls. After
  # external_links, whose links it takes along, and inject_song_wishes, so
  # ℹ️ comes after the ❤️. See
  # decisions/2026-12-02-a-songs-infos-are-a-dialog-opened-from-its-title-slide.md.
  def inject_song_infos(html)
    doc = Nokogiri::HTML(html)
    body = doc.at_css('body')
    song_stacks(doc).each do |stack|
      title = stack.at_css('> section.level1')
      about = stack.css('> section.level2').find { |slide| slide.at_css('> h2')&.text&.strip == ABOUT_HEADING }
      next unless title && title['id'] && about && body

      id = "info-#{title['id']}"
      dialog = Nokogiri::XML::Node.new('dialog', doc)
      dialog['id'] = id
      dialog['class'] = 'overlay-modal song-info-modal'
      dialog['aria-labelledby'] = "#{id}-title"
      box = Nokogiri::XML::Node.new('div', doc)
      box['class'] = 'modal-box'
      dialog.add_child(box)
      heading = about.at_css('> h2')
      heading['id'] = "#{id}-title"
      heading['tabindex'] = '-1'
      heading['autofocus'] = 'autofocus'
      box.add_child(heading)
      content = Nokogiri::XML::Node.new('div', doc)
      content['class'] = 'song-info-content'
      about.children.each { |node| content.add_child(node) }
      box.add_child(content)
      buttons = Nokogiri::XML::Node.new('div', doc)
      buttons['class'] = 'modal-buttons'
      close = Nokogiri::XML::Node.new('button', doc)
      close['type'] = 'button'
      close['class'] = 'song-info-close'
      close.content = 'Schliessen'
      buttons.add_child(close)
      box.add_child(buttons)
      body.add_child(dialog)
      about.remove

      button = Nokogiri::XML::Node.new('button', doc)
      button['type'] = 'button'
      button['class'] = 'song-info'
      button['aria-haspopup'] = 'dialog'
      button['aria-controls'] = id
      icon_box = Nokogiri::XML::Node.new('span', doc) # as the ❤️'s, see wish_button
      icon_box['class'] = 'song-info-icon'
      icon_box.add_child(icon(doc, 'info-circle'))
      button.add_child(icon_box)
      label = Nokogiri::XML::Node.new('span', doc)
      label['class'] = 'visually-hidden'
      label.content = ABOUT_HEADING
      button.add_child(label)
      title.add_child(button)
    end
    doc.to_html
  end

  # The links of a slide (a song's YouTube video, its tab source, …) never take
  # the song book's tab away: coming back to it meant loading it anew, slow on
  # a slow connection and impossible without one, and a page in a session (an
  # open socket) is often kept out of the back/forward cache. A YouTube video
  # plays in a dialog of its own instead (body-controls.html), from its embed
  # address: YouTube's own pages, like most tab sites, refuse to be framed
  # (X-Frame-Options, frame-ancestors). From youtube-nocookie.com, so a visit
  # to the song book sets no YouTube cookie, as it asks Google for no font. Any
  # other link opens in a new tab. Not print.html: paper has no tabs.
  def external_links(html)
    doc = Nokogiri::HTML(html)
    doc.css('.slides section a[href^="http"]').each do |link|
      if (video = youtube_embed(link['href']))
        link['data-video'] = video
      else
        link['target'] = '_blank'
        link['rel'] = 'noopener'
      end
    end
    doc.to_html
  end

  # A YouTube watch address (`youtube.com/watch?v=…`, `youtu.be/…`) as the
  # address of its embedded player, or nil for any other link.
  def youtube_embed(href)
    uri = URI(href)
    id = case uri.host
         when 'www.youtube.com', 'youtube.com', 'm.youtube.com'
           URI.decode_www_form(uri.query || '').assoc('v')&.last if uri.path == '/watch'
         when 'youtu.be'
           uri.path.delete_prefix('/')
         end
    "https://www.youtube-nocookie.com/embed/#{id}?autoplay=1" if id&.match?(/\A[\w-]+\z/)
  rescue URI::InvalidURIError
    nil
  end

  # sw.js, the service worker (lib/service-worker.js), for the finished
  # index.html: it keeps the page and every script and stylesheet it loads
  # from its own site (read off the page itself, so the list never falls
  # behind it). VERSION is a hash of them all, so a build that changes any of
  # them changes sw.js, which is how the browser learns of it. `root` is
  # where style/ is: the build's paths (`style/…`, `./style/…`) and the
  # fixtures' (`/style/…`) both start from there.
  def service_worker(index_html, root:)
    files = page_files(index_html)
    version = Digest::SHA256.new
    version << index_html
    files.each { |url| version << File.binread(File.join(root, url.sub(%r{\A\.?/}, ''))) }
    File.read(File.expand_path('service-worker.js', __dir__), encoding: 'UTF-8')
        .sub('{{version}}', version.hexdigest[0, 16])
        .sub('{{files}}', JSON.generate(files))
  end

  # The scripts and stylesheets the page loads from its own site, as it names
  # them: what the service worker keeps, and what the build compresses
  def page_files(index_html)
    Nokogiri::HTML(index_html, nil, 'UTF-8').css('script[src], link[rel="stylesheet"][href]')
            .map { |el| el['src'] || el['href'] }
            .reject { |url| url.match?(%r{\A(?:[a-z]+:)?//}i) }
            .uniq
  end

  # A .br beside each of `paths` (relative to `root`), for .htaccess to serve
  # to a browser that takes Brotli. Uberspace's nginx gzips on the fly, at its
  # lowest level, and speaks no Brotli: the page went over the wire as 158 KB,
  # as a .br it is 96 KB. Every .br of an earlier build goes first, so none is
  # left to stand for a file that has changed since: `paths` empty (./build
  # --dev) only clears them.
  def precompress!(root, paths)
    Dir[File.join(root, '{index.html,sw.js}.br'), File.join(root, 'style', '**', '*.br')].each { |file| File.delete(file) }
    paths.each do |path|
      file = File.join(root, path.sub(%r{\A\.?/}, ''))
      output, status = Open3.capture2e('brotli', '--best', '--force', "--output=#{file}.br", file)
      raise "brotli failed for #{file}:\n#{output}" unless status.success?
    end
  rescue Errno::ENOENT => e
    raise e unless e.message.include?('brotli')
    raise 'brotli is missing: brew install brotli'
  end

  # Everything below is shared by `build` and spec/support/fixture_builder.rb,
  # so the specs exercise the pipeline that builds the song book, not a copy.
  # `assets` is how the pages reach style/: "style/" beside index.html,
  # "/style/" for the fixtures served from spec/fixtures/.

  def songbook_markdown(song_files, introduction_path)
    songs = song_files.map { |file| transform_chords(merge_about_section(File.read(file, encoding: 'UTF-8'))) }
    [FRONTMATTER, File.read(introduction_path, encoding: 'UTF-8'), *songs].map(&:rstrip).join("\n\n") + "\n"
  end

  # Returns what Pandoc printed (warnings); raises if it failed.
  def pandoc!(markdown_path, output_path, theme:, revealjs_url:)
    output, status = Open3.capture2e(
      'pandoc', '-f', 'markdown+hard_line_breaks', '-t', 'revealjs', '-s', markdown_path, '-o', output_path,
      '--slide-level=2', '--syntax-highlighting=none', '--toc', '--toc-depth=1',
      '-V', "theme=#{theme}", '-V', 'progress=false', '-V', "revealjs-url=#{revealjs_url}", '-V', 'disableLayout=true'
    )
    raise "pandoc failed for #{output_path}:\n#{output}" unless status.success?
    output
  end

  def post_process_index(html, assets:, multiplex:, tags: [], service_worker: nil)
    html = rename_title_slide_id(html)
    html = html.sub('<style>', %(<link rel="stylesheet" href="#{assets}fonts/fonts.css">\n  <style>) + style_file('night.css') + style_file('shared.css'))
    html = without_pandoc_plugins(html)
    html = html.sub('keyboard: true,', "keyboard: { 83: null }, // 's' disabled (was: speaker notes)")
               .sub("controlsLayout: 'bottom-right',", "controlsLayout: 'edges',")
               .sub("display: 'block',", "display: 'flex',")
    # Coming back to the page, Reveal would move the focus to <body>, and a
    # screen reader with it, away from the line it was reading. Reveal reads
    # this as it starts and never again: a later Reveal.configure is too late.
    html = html.sub('controls: true,', "controls: true,\n        focusBodyOnPageVisibilityChange: false,")
    # body-controls.html goes in *after* the Reveal-config rewrites above: it
    # configures Reveal too (a `keyboard: true` when a session ends), and a
    # sub that ran first would clobber that line instead of Pandoc's init.
    # {{assets}}: an image there lives under style/ like everything else, but
    # at another path for the build than for the spec fixtures.
    controls = style_file('body-controls.html').strip.gsub('{{assets}}', assets)
    # SERVICE_WORKER: where sw.js is, or null (./dev), which unregisters any
    html = html.sub('<body>', "<body>#{icon_sprite}<script>window.MULTIPLEX=#{multiplex.to_json};window.SERVICE_WORKER=#{service_worker.to_json};</script>" + controls)
    # slide-zoom.js first: the slides are already on screen once Reveal has
    # initialised, and nothing may hold up their first fit. The song book's own
    # scripts go in the page, like its stylesheets: no request each to wait
    # for. The vendored two load `async`, and no script waits for them: 🔥
    # starts on `load`, which waits for them too, and the QR code is drawn once
    # its dialog opens. socket.io's client comes from style/, not from the
    # relay's host: there, a slow relay held up every script after it (the
    # chords, the TOC filter), and one out of reach left 🔥 dead until a reload.
    own = ->(name) { "  <script>\n#{style_file(name)}</script>\n" }
    vendored = ->(path) { %(  <script src="#{assets}#{path}" async></script>\n) }
    scripts = [own['slide-zoom.js'], vendored['socketio/socket.io.js'], own['sha256.js'], vendored['qrcodejs/qrcode.min.js'],
               own['chords.js'], own['toc-filter.js'], own['wishes.js'], own['screen-reader.js']]
    html = html.sub('</body>') { scripts.join + '</body>' }
    without_comments(wrap_slide_content(chord_buttons(inject_next_song_buttons(inject_next_line_previews(inject_song_languages(inject_song_infos(inject_song_wishes(inject_toc_filter(external_links(split_song_artist(html)), tags: tags))), tags: tags))))))
  end

  def post_process_print(html, assets:)
    html = html.sub('<style>', '<style>' + style_file('serif.css') + style_file('shared.css'))
    # ABOUT_HEADING carries tags, resource links and alternate fingerings — all
    # screen features, useless on paper (merge_about_section folds instructions
    # into this one section, so stripping it alone is enough). Pandoc slugifies
    # the heading text verbatim (lowercased, spaces to hyphens, "ü" kept as-is)
    # for the id, with a "-N" suffix to disambiguate it across songs.
    html = html.gsub(/<section id="infos-über-das-lied[-\d]*?" class="slide level2">.*?<\/section>/m, '')
    html = rename_title_slide_id(html)
    html = html.sub('<body>', "<body>#{icon_sprite}") # for the icons the Introduction names the buttons by
    html = html.sub('<section class="deck-title-slide"', %(<section class="deck-title-slide" data-background-image="#{assets}background.jpg"))
    wrap_slide_content(split_song_artist(without_pandoc_plugins(html)))
  end

  def style_file(name)
    File.read(File.join(STYLE_DIR, name), encoding: 'UTF-8')
  end

  # The song book's own code is written for whoever works on it next, its
  # comments often as long as the code. A phone needs none of them, and on a
  # slow connection they were a fifth of the page's download: prose, which
  # compresses far worse than markup does. So they stay in style/ and are left
  # out of the page that ships: those of its inline scripts and its <style>
  # (ours and Pandoc's template's), and its <!-- -->. No minifier, nothing it
  # could get wrong: only what is surely a comment goes.
  def without_comments(page)
    page.split(%r{(<script>.*?</script>|<style>.*?</style>)}m).each_with_index.map do |part, i|
      if i.even? then part.gsub(/^[ \t]*<!--.*?-->[ \t]*\n/m, '').gsub(/<!--.*?-->/m, '')
      elsif part.start_with?('<script>') then js_without_comments(part)
      else css_without_comments(part)
      end
    end.join
  end

  # JavaScript: a line that is nothing but a `//` comment. One after code
  # stays, since telling it from a `//` in a string or a regular expression
  # takes a parser, and few are left. A template literal spanning lines could
  # hold such a line and lose it; none does.
  def js_without_comments(js)
    js.gsub(%r{^[ \t]*//.*\n}, '')
  end

  # CSS: every /* */, with its line where it has one to itself. No string or
  # url() in the stylesheets holds a "/*".
  def css_without_comments(css)
    css.gsub(%r{^[ \t]*/\*(?:(?!\*/).)*\*/[ \t]*\n}m, '').gsub(%r{[ \t]*/\*(?:(?!\*/).)*\*/}m, '')
  end

  # The icons' <symbol>s (see icon), in the page itself: no request to wait
  # for, and nothing for the service worker to miss offline
  def icon_sprite
    style_file('icons/icons.svg').strip
  end

  # Pandoc's template loads the notes, search and zoom plugins from their
  # reveal.js 5 paths; the song book uses none of them.
  def without_pandoc_plugins(html)
    html.gsub(%r{  <script src="[^"]*/plugin/(notes|search|zoom)/\1\.js"></script>\n}, '')
        .sub("plugins: [\n          RevealNotes,\n          RevealSearch,\n          RevealZoom\n        ]", 'plugins: []')
  end
end
