# frozen_string_literal: true

require "test_helper"

# `select` is the projection parameter: it decides which columns come back.
# It is deliberately distinct from records.search's `fields`, which decides
# which columns are *searched*.
class FieldSelectionTest < Minitest::Test
  include SeedHelper

  def setup
    TestConfig.install!
    seed!(reads_per_post: { 1 => 2, 2 => 1 }, video_posts: [2])
  end

  def test_list_returns_only_the_selected_columns
    res = payload(
      McpRailsNlrai::Tools::Read::ListRecords.call(
        model: "Post", select: %w[id title], server_context: {}
      )
    )
    record = res[:records].first

    assert_equal %w[id title], record.keys - %w[_model _primary_key_value]
    refute record.key?("content"), "content is the whole point: it must be droppable"
  end

  def test_list_without_select_stays_backward_compatible
    res = payload(McpRailsNlrai::Tools::Read::ListRecords.call(model: "Post", server_context: {}))

    assert res[:records].first.key?("content")
  end

  def test_get_returns_only_the_selected_columns
    res = payload(
      McpRailsNlrai::Tools::Read::GetRecord.call(
        model: "Post", id: 1, select: %w[id slug], server_context: {}
      )
    )

    assert_equal %w[id slug], res[:record].keys - %w[_model _primary_key_value]
  end

  def test_search_returns_only_the_selected_columns
    res = payload(
      McpRailsNlrai::Tools::Read::SearchRecords.call(
        model: "Post", query: "Post 1", select: %w[id title], server_context: {}
      )
    )

    assert_equal %w[id title], res[:records].first.keys - %w[_model _primary_key_value]
  end

  def test_denied_column_cannot_be_selected
    res = McpRailsNlrai::Tools::Read::ListRecords.call(
      model: "Post", select: %w[id internal_notes], server_context: {}
    )

    assert error?(res), "a deny-listed column must not become readable through select"
  end

  def test_unknown_column_is_rejected
    res = McpRailsNlrai::Tools::Read::ListRecords.call(
      model: "Post", select: %w[id nope], server_context: {}
    )

    assert error?(res)
  end
end
