# frozen_string_literal: true

require "test_helper"

class AggregateRecordsTest < Minitest::Test
  include SeedHelper

  def setup
    TestConfig.install!
    seed!(reads_per_post: { 1 => 12, 2 => 5, 3 => 30, 4 => 1 }, video_posts: [3])
  end

  def call(**args)
    McpRailsNlrai::Tools::Read::AggregateRecords.call(server_context: {}, **args)
  end

  def test_groups_by_column_and_counts_ordered_desc_by_default
    res = payload(call(model: "PostRead", group_by: "post_id"))

    assert_equal "count", res[:function]
    assert_equal [[3, 30], [1, 12], [2, 5], [4, 1]],
                 res[:groups].map { |g| [g[:key], g[:value]] }
    assert_equal 4, res[:total_groups]
    assert_equal 4, res[:returned]
  end

  def test_limit_truncates_the_ranking
    res = payload(call(model: "PostRead", group_by: "post_id", limit: 2))

    assert_equal [3, 1], res[:groups].map { |g| g[:key] }
    assert_equal 2, res[:returned]
    assert_equal 4, res[:total_groups], "total_groups reports the full cardinality, not the page"
  end

  def test_limit_is_clamped_to_configured_max
    res = payload(call(model: "PostRead", group_by: "post_id", limit: 10_000))

    assert_equal 50, res[:limit]
  end

  def test_order_by_key_ascending
    res = payload(call(model: "PostRead", group_by: "post_id", order: "key asc"))

    assert_equal [1, 2, 3, 4], res[:groups].map { |g| g[:key] }
  end

  def test_filters_apply_before_grouping
    res = payload(call(model: "PostRead", group_by: "post_id", filters: { "post_id" => { "in" => [1, 2] } }))

    assert_equal [[1, 12], [2, 5]], res[:groups].map { |g| [g[:key], g[:value]] }
    assert_equal 2, res[:total_groups]
  end

  def test_sum_over_a_numeric_field
    res = payload(call(model: "PostRead", group_by: "post_id", function: "sum", field: "seconds_spent", limit: 1))

    assert_equal "sum", res[:function]
    assert_equal [[3, 300]], res[:groups].map { |g| [g[:key], g[:value]] }
  end

  def test_sum_requires_a_field
    assert error?(call(model: "PostRead", group_by: "post_id", function: "sum"))
  end

  def test_rejects_unknown_function
    assert error?(call(model: "PostRead", group_by: "post_id", function: "median"))
  end

  def test_rejects_group_by_on_a_denied_field
    assert error?(call(model: "Post", group_by: "internal_notes"))
  end

  def test_rejects_group_by_on_an_unknown_column
    assert error?(call(model: "PostRead", group_by: "post_id; drop table posts"))
  end

  def test_rejects_a_model_that_is_not_exposed
    assert error?(call(model: "ActiveRecord::Base", group_by: "id"))
  end

  def test_group_by_is_required_to_be_a_real_column_on_the_model
    assert error?(call(model: "Post", group_by: "post_id"))
  end
end
