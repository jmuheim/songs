require 'capybara/rspec'
require 'capybara/cuprite'
require_relative 'support/file_server'
require_relative 'support/multiplex_server'
require_relative 'support/fixture_builder'
require_relative 'support/session_helpers'

PROJECT_ROOT = File.expand_path('..', __dir__)

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.shared_context_metadata_behavior = :apply_to_host_groups
  config.filter_run_when_matching :focus
  config.disable_monkey_patching!
  config.warnings = true
  config.order = :random
  Kernel.srand config.seed

  # Chrome cold-starts on the first browser example of a run. On a loaded CI
  # runner that launch handshake occasionally exceeds process_timeout, and the
  # ProcessTimeoutError reddens the whole run (and blocks the deploy) on whatever
  # example happened to go first — not a real assertion failure. Waiting longer
  # doesn't help a launch that failed rather than lagged, so force the browser up
  # before each feature example and, on a boot timeout, tear the dead process
  # down and retry the launch instead of failing. After the first example the
  # browser is already running, so this is a cheap no-op for the rest of the run.
  config.prepend_before(:each, type: :feature) do
    attempts = 0
    begin
      page.driver.browser
    rescue Ferrum::ProcessTimeoutError
      raise if (attempts += 1) >= 3
      page.driver.quit
      retry
    end
  end
end

Capybara.register_driver(:cuprite) do |app|
  Capybara::Cuprite::Driver.new(
    app,
    headless:    true,
    window_size: [1280, 800],
    # Ferrum's default 10s wait for Chrome to hand back its websocket URL is too
    # tight for a cold start on a loaded CI runner — it timed out on a resize and
    # reddened an otherwise-green run, blocking the deploy. 30s absorbs that; it
    # only bounds the browser launch, so it costs nothing on a fast local start.
    process_timeout: 30,
    browser_options: { 'no-sandbox': nil },
    # The corner buttons fade out a few seconds after a page loads
    # (body-controls.html), and Cuprite counts a faded one as invisible. In the
    # specs they stay, on every page of every session; the spec of the fading
    # turns it back on (`fading_controls`). And no service worker: its cache
    # would outlast an example, and serve the next one; offline_spec.rb,
    # which is about it, turns it back on. And the chords shown, hidden by
    # default for a reader: the slide zoom's scales are measured with them,
    # and most examples click them. The chord visibility example, which is
    # about that default, takes it back.
    extensions: [{ source: 'window.CONTROLS_STAY = true; window.SERVICE_WORKER_OFF = true; window.CHORDS_SHOWN = true;' }]
  )
end

Capybara.default_driver    = :cuprite
Capybara.javascript_driver = :cuprite
Capybara.default_max_wait_time = 10
Capybara.run_server = false

module BrowserHelpers
  def song_count
    Dir[File.join(FixtureBuilder::SONGS_DIR, '*.md')].size
  end

  # Poll until Reveal.js is ready instead of a fixed sleep.
  # Typical init time is ~0.3 s; this avoids burning the remaining ~1.2 s.
  def wait_for_reveal(timeout: 5)
    deadline = Time.now + timeout
    sleep 0.05 until page.evaluate_script("!!(window.Reveal && Reveal.isReady())") ||
                     Time.now > deadline
    raise "Reveal.js did not initialize within #{timeout}s" \
      unless page.evaluate_script("!!(window.Reveal && Reveal.isReady())")

    # Without this, a slide can still be mid-transition (translating into
    # place) right after its section gets the .present class, and clicking
    # a link inside it raises Ferrum::NodeMovingError. Reveal.js's own
    # 'none' transition makes slide changes apply instantly.
    page.evaluate_script("Reveal.configure({ transition: 'none' })")
  end

  # Types into whatever has the focus, as a person would: send_keys on a node
  # would focus that node first
  def press(*keys)
    page.driver.browser.keyboard.type(*keys)
  end

  def active_element_id
    page.evaluate_script("document.activeElement && document.activeElement.id")
  end

  # Where the deck is: [song or page, slide within it]
  def slide_indices
    page.evaluate_script("[Reveal.getIndices().h, Reveal.getIndices().v]")
  end

  # A slide's next-line preview fades in only a few seconds after the slide is
  # shown (shared.css), and Cuprite counts an element at opacity 0 as
  # invisible. Run that fade to its end, as if the reader had waited.
  def finish_next_line_fade
    page.execute_script(<<~JS)
      document.querySelectorAll('.reveal .next-line').forEach(function (preview) {
        preview.getAnimations().forEach(function (animation) { animation.finish(); });
      });
    JS
  end

  # Poll a JS expression instead of a fixed sleep, for state that Capybara's
  # have_css/have_text matchers can't observe directly (Reveal.js indices,
  # inline style values, etc).
  def wait_for_js(condition, timeout: 2)
    deadline = Time.now + timeout
    sleep 0.02 until page.evaluate_script(condition) || Time.now > deadline
  end
end

RSpec::Matchers.define :have_visible do |selector|
  match                        { |page| page.has_css?(selector, visible: true) }
  match_when_negated           { |page| page.has_css?(selector, visible: :hidden) }
  description                  { "have #{selector} visible" }
  failure_message              { "expected #{selector} to be visible" }
  failure_message_when_negated { "expected #{selector} to be hidden" }
end

RSpec.configure do |config|
  config.include BrowserHelpers, type: :feature
  config.include SessionHelpers, type: :feature
end
