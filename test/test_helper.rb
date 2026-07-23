# frozen_string_literal: true

require "minitest/autorun"
require "active_record"
require "mcp_rails_nlrai"
# The HTTP layer is only auto-required inside a Rails engine; tests boot
# without one.
require "mcp_rails_nlrai/http/transport_factory"

# In-memory schema shared by every test. Mirrors the shape that actually
# hurts in production: a content table with a big text column, and a join
# table with one row per read.
ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
ActiveRecord::Schema.verbose = false
ActiveRecord::Schema.define do
  create_table :posts, force: true do |t|
    t.string  :title
    t.string  :slug
    t.text    :content
    t.string  :video_id
    t.integer :category_id
    t.boolean :published, default: true
    t.string  :internal_notes
  end

  create_table :post_reads, force: true do |t|
    t.integer :post_id
    t.integer :user_id
    t.integer :seconds_spent
    t.datetime :created_at
  end
end

class Post < ActiveRecord::Base; end
class PostRead < ActiveRecord::Base; end

module TestConfig
  RAW = {
    "server_name" => "test",
    "limits" => { "max_records_per_list" => 50 },
    "audit_log" => { "enabled" => false },
    "models" => {
      "Post" => {
        "read" => true,
        "fields" => { "deny" => ["internal_notes"] }
      },
      "PostRead" => { "read" => true }
    }
  }.freeze

  def self.install!
    McpRailsNlrai.configuration = McpRailsNlrai::Configuration.new(raw: RAW, app_root: Dir.pwd)
    McpRailsNlrai::Tools::Base.reset_memoized_helpers!
  end
end

module SeedHelper
  # reads_per_post: { post_id => count }
  def seed!(reads_per_post:, video_posts: [])
    Post.delete_all
    PostRead.delete_all

    reads_per_post.each_key do |post_id|
      Post.create!(
        id: post_id,
        title: "Post #{post_id}",
        slug: "post-#{post_id}",
        content: "<p>#{'x' * 500}</p>",
        video_id: video_posts.include?(post_id) ? "vid#{post_id}" : nil,
        category_id: 1,
        internal_notes: "secret #{post_id}"
      )
    end

    reads_per_post.each do |post_id, count|
      count.times { |i| PostRead.create!(post_id: post_id, user_id: i + 1, seconds_spent: 10) }
    end
  end

  # Tools answer with an MCP::Tool::Response; tests care about the payload.
  def payload(response)
    response.structured_content
  end

  def error?(response)
    payload(response).is_a?(Hash) && payload(response).key?(:error)
  end
end
