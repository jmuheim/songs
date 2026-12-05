require 'open3'
require 'tmpdir'
require 'fileutils'
require_relative '../../lib/build_helpers'

# The .br files ./build writes for .htaccess to serve (precompress! in
# lib/build_helpers.rb). A stale one would stand for a file that has changed
# since, and the browser would get the old file.
RSpec.describe 'precompress!' do
  include BuildHelpers

  around do |example|
    Dir.mktmpdir do |root|
      @root = root
      FileUtils.mkdir_p(File.join(root, 'style', 'revealjs'))
      File.write(File.join(root, 'index.html'), '<p>Liederbuch</p>' * 100)
      File.write(File.join(root, 'sw.js'), "const VERSION = 'x';\n")
      File.write(File.join(root, 'style', 'revealjs', 'reveal.css'), "a { color: red; }\n" * 50)
      File.write(File.join(root, 'style', 'gone.js.br'), 'from an earlier build')
      example.run
    end
  end

  def decoded(path)
    output, status = Open3.capture2('brotli', '--decompress', '--stdout', File.join(@root, path), binmode: true)
    expect(status).to be_success
    output
  end

  it 'writes a .br beside each file, which decodes to it, by the paths the page names them by' do
    precompress!(@root, ['index.html', 'sw.js', './style/revealjs/reveal.css'])
    %w[index.html sw.js style/revealjs/reveal.css].each do |path|
      expect(decoded("#{path}.br")).to eq(File.binread(File.join(@root, path)))
    end
    expect(File.size(File.join(@root, 'index.html.br'))).to be < File.size(File.join(@root, 'index.html')) / 10
  end

  it "leaves no .br of an earlier build, and with no paths (./build --dev) writes none" do
    precompress!(@root, ['index.html'])
    expect(Dir.glob('**/*.br', base: @root)).to eq(['index.html.br'])
    precompress!(@root, [])
    expect(Dir.glob('**/*.br', base: @root)).to be_empty
  end
end

RSpec.describe 'page_files' do
  include BuildHelpers

  it "lists the page's own scripts and stylesheets as it names them, not another site's, nor an inline script" do
    page = <<~HTML
      <link rel="stylesheet" href="./style/revealjs/dist/reveal.css">
      <link rel="stylesheet" href="https://fonts.example/font.css">
      <script>var inline = 1;</script>
      <script src="style/socketio/socket.io.js" async></script>
      <script src="//cdn.example/x.js"></script>
    HTML
    expect(page_files(page)).to eq(['./style/revealjs/dist/reveal.css', 'style/socketio/socket.io.js'])
  end
end
