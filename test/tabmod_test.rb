require "minitest/autorun"
require "open3"
require "rbconfig"
require "tmpdir"
require "fileutils"

class TabmodTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SCRIPT = File.join(ROOT, "tabmod")

  # Runs tabmod in interactive mode on one line; returns [translated, stderr].
  def translate(line, *args)
    out, err, status = Open3.capture3(RbConfig.ruby, SCRIPT, *args, stdin_data: "#{line}\n\n", chdir: ROOT)
    assert status.success?, err
    [out.lines[1].to_s.chomp, err]
  end

  # Runs tabmod on a file; returns [output file contents, stderr].
  def process(content, *args)
    Dir.mktmpdir do |dir|
      input = File.join(dir, "song.txt")
      File.binwrite(input, content)
      _, err, status = Open3.capture3(RbConfig.ruby, SCRIPT, "--file=#{input}", *args, chdir: ROOT)
      assert status.success?, err
      [File.binread(File.join(dir, "song-modified.txt")), err]
    end
  end

  # #6
  def test_shifting_below_the_lowest_note_marks_x_instead_of_wrapping
    out, err = translate("+1 -1 +2", "--shift=-3")
    assert_equal "X  X  X ", out
    assert_includes err, "-1"
  end

  def test_each_note_is_shifted_only_once
    assert_equal "+1 -1 +2", translate("+2 -2'' -2", "--shift=-2")[0]
  end

  def test_unlisted_note_is_left_alone_with_a_warning
    out, err = translate("-3' +4", "--shift=1")
    assert_equal "-3' -4", out
    assert_includes err, "-3'"
  end

  def test_diatonic_draw_two_is_shifted_as_blow_three
    assert_equal "-3''", translate("-2", "-d", "--shift=1")[0]
  end

  def test_shifting_the_sample_song_changes_only_the_notes
    sample = File.binread(File.join(ROOT, "wanderC.txt"))
    out, _ = process(sample, "--shift=1")
    notes = /[+\-]\d+'*|X */
    assert_equal sample.split(notes, -1), out.split(notes, -1)
    assert_includes out, " -5 -6 -7  -5 -7 +7 -8 +7\n I  wonder as  I  wander\n"
  end

  def test_missing_final_newline_is_preserved
    assert_equal "+4 la\nend", process("-3 la\nend", "--shift=1")[0]
  end

  # #7
  def test_lowest_note_is_shifted_down_to_x
    assert_equal "X ", translate("+1", "--shift=-1")[0]
  end

  def test_highest_note_is_shifted_up_to_x
    assert_equal "X  ", translate("+10", "--shift=1")[0]
  end

  def test_lowest_and_highest_notes_shift_inwards
    assert_equal "-1", translate("+1", "--shift=1")[0]
    assert_equal "+10'", translate("+10", "--shift=-1")[0]
  end

  # #8
  def test_summarize_with_shift_lists_the_shifted_holes
    out, _ = process("+4 -4\n", "--shift=1", "--summarize")
    assert_equal "-4 +5\n\nNotes/Holes Used:\n -4 +5\n", out
  end

  def test_summarize_a_file_without_tabs
    assert_equal "just lyrics\n", process("just lyrics\n", "--summarize")[0]
    assert_equal "just lyrics\n", process("just lyrics\n", "--shift=1", "--summarize")[0]
  end

  def test_summary_does_not_report_plus_one_for_plus_ten
    out, _ = process("+10\n", "--summarize")
    assert_equal "Notes/Holes Used:\n  C \n +10\n", out[/Notes.*/m]
  end

  # #9
  def test_runs_from_another_directory_through_a_symlink
    Dir.mktmpdir do |dir|
      bin = File.join(dir, "bin")
      Dir.mkdir(bin)
      File.symlink(SCRIPT, File.join(bin, "tabmod"))
      env = { "PATH" => "#{bin}:#{File.dirname(RbConfig.ruby)}:#{ENV["PATH"]}" }
      out, err, status = Open3.capture3(env, "tabmod", stdin_data: "+4\n\n", chdir: dir)
      assert status.success?, err
      assert_equal " C", out.lines[1].chomp
    end
  end

  # #10
  def test_space_before_an_unsigned_number_is_kept
    assert_equal " G  C", translate("-2 4")[0]
    assert_equal "+4 -4", translate("-3 4", "--shift=1")[0]
  end

  def test_numbers_beyond_the_harp_are_not_split
    assert_equal " C 12 times", translate("+4 12 times")[0]
  end

  def test_final_diatonic_draw_two_is_translated
    assert_equal " G  B  G", translate("-2 -3 -2", "-d")[0]
  end

  def test_diatonic_draw_two_keeps_the_following_character
    assert_equal " G B", translate("-2-3", "-d")[0]
  end

  # #3
  def test_one_is_not_matched_inside_ten
    assert_equal " C   A   C  D", translate("+10 -10 +1 -1")[0]
    assert_equal "X   +10' -1 +2", translate("+10 -10 +1 -1", "--shift=1")[0]
    assert_equal " C   A   C  D", translate("+10 -10 +1 -1", "-d")[0]
  end

  def test_adjacent_and_chord_indicators_are_matched_whole
    assert_equal "( C  A ) C D", translate("(+10-10)+1-1")[0]
    assert_equal "(+10+10')-1+2", translate("(+10'-10)+1-1", "--shift=1")[0]
  end

  # #4
  def test_listed_bends_are_translated_as_their_own_notes
    assert_equal " F#   G  B    C ", translate("-2'' -2 +10' +10")[0]
  end

  def test_unlisted_bends_are_not_read_as_the_plain_note
    line = "-2* -2** -2' -10* +10**"
    assert_equal line, translate(line)[0]
    assert_equal line, translate(line, "-d")[0]
  end

  def test_unlisted_bends_are_not_shifted_as_the_plain_note
    out, err = translate("-2** -2", "--shift=1")
    assert_equal "-2** +3", out
    assert_includes err, "-2**"

    assert_equal "-2** -3''", translate("-2** -2", "-d", "--shift=1")[0]
  end

  def test_summary_does_not_report_the_plain_note_for_a_bend
    out, _ = process("-2**\n", "--summarize")
    assert_equal "-2**\n-2**\n", out
  end

  def test_lyrics_are_unchanged
    lyrics = "* ou-t under the sky *\nrock'n'roll, 100% \"live\"\n"
    assert_equal lyrics, process(lyrics)[0]
    assert_equal lyrics, process(lyrics, "--shift=1")[0]
    assert_equal " C la-di-da\n+4 la-di-da\n", process("+4 la-di-da\n")[0]
  end
end
