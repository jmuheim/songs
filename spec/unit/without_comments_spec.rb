require 'open3'
require 'tmpdir'
require_relative '../../lib/build_helpers'

# The page ships without the comments of its inline code (without_comments in
# lib/build_helpers.rb): on a slow connection they were a fifth of its
# download. Only what is surely a comment may go.
RSpec.describe 'without_comments' do
  include BuildHelpers

  it "drops a script's lines that are nothing but a // comment, and keeps one after code" do
    js = <<~JS
      // what follows
        // indented
      var url = 'https://lied.li/'; // after code: stays
      var re = /\\/\\//;
      function f() {}
    JS
    expect(js_without_comments(js)).to eq(<<~JS)
      var url = 'https://lied.li/'; // after code: stays
      var re = /\\/\\//;
      function f() {}
    JS
  end

  it 'drops every CSS comment, with its line where it has one to itself' do
    css = <<~CSS
      /* A rule's reason,
         over two lines */
      a {
        color: red; /* after a declaration */
        margin: 0 /* between values */ auto;
      }
      /* one */ b { color: blue; }
    CSS
    expect(css_without_comments(css)).to eq(<<~CSS)
      a {
        color: red;
        margin: 0 auto;
      }
       b { color: blue; }
    CSS
  end

  it "takes <!-- --> out of the page, and leaves an attribute's /* and a lyric's // alone" do
    page = <<~HTML
      <style>
      /* x */
      a { color: red; }</style>
      <!-- a note
           for whoever reads it -->
      <input type="file" accept="image/*"><!-- inline -->
      <p>Lyrics // with slashes</p>
      <script>
        // a comment
        var a = 1;
      </script>
      <script src="style/socketio/socket.io.js" async></script>
    HTML
    expect(without_comments(page)).to eq(<<~HTML)
      <style>
      a { color: red; }</style>
      <input type="file" accept="image/*">
      <p>Lyrics // with slashes</p>
      <script>
        var a = 1;
      </script>
      <script src="style/socketio/socket.io.js" async></script>
    HTML
  end

  # What it takes for granted of the song book's own code
  describe 'the code it is used on' do
    it 'holds no "/*" in a CSS string or url()' do
      %w[night.css shared.css].each do |name|
        expect(style_file(name)).not_to match(%r{["'(][^"'()\n]*/\*}), name
      end
    end

    it 'is still valid JavaScript without its comments' do
      scripts = %w[slide-zoom.js sha256.js chords.js toc-filter.js wishes.js screen-reader.js].to_h { |name| [name, style_file(name)] }
      style_file('body-controls.html').scan(%r{<script>(.*?)</script>}m).each_with_index { |(js), i| scripts["body-controls.html, script #{i + 1}"] = js }
      Dir.mktmpdir do |dir|
        scripts.each do |name, js|
          path = File.join(dir, 'script.js')
          File.write(path, js_without_comments(js))
          output, status = Open3.capture2e('node', '--check', path)
          expect(status).to be_success, "#{name}:\n#{output}"
        end
      end
    end
  end
end
