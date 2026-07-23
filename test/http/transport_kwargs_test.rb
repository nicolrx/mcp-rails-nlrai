# frozen_string_literal: true

require "test_helper"

# mcp >= 0.25 turns on DNS-rebinding protection by default: the transport only
# accepts loopback Host headers unless `allowed_hosts:` is passed. A gem whose
# entire purpose is a remote, proxied deployment must therefore say something
# about hosts, or every request to the public domain gets a 403.
class TransportKwargsTest < Minitest::Test
  SUPPORTED = %i[stateless session_idle_timeout allowed_hosts allowed_origins dns_rebinding_protection].freeze
  OLD_MCP = %i[stateless session_idle_timeout].freeze

  def config_with(http)
    raw = TestConfig::RAW.merge("http" => http)
    McpRailsNlrai::Configuration.new(raw: raw, app_root: Dir.pwd)
  end

  def kwargs(http, supported: SUPPORTED)
    McpRailsNlrai::Http::TransportFactory.transport_kwargs(config_with(http), supported)
  end

  def test_configured_hosts_are_passed_to_the_transport
    k = kwargs({ "enabled" => true, "allowed_hosts" => ["app.example.com"] })

    assert_equal ["app.example.com"], k[:allowed_hosts]
    refute k.key?(:dns_rebinding_protection), "protection stays on when hosts are declared"
  end

  def test_configured_origins_are_passed_to_the_transport
    k = kwargs({ "enabled" => true, "allowed_hosts" => ["app.example.com"],
                 "allowed_origins" => ["https://app.example.com"] })

    assert_equal ["https://app.example.com"], k[:allowed_origins]
  end

  def test_without_allowed_hosts_the_transport_check_is_disabled
    # Otherwise upgrading the mcp dependency takes a working deployment down:
    # the public Host is not loopback, so every request 403s.
    k = kwargs({ "enabled" => true })

    assert_equal false, k[:dns_rebinding_protection]
    refute k.key?(:allowed_hosts)
  end

  def test_old_mcp_versions_receive_neither_key
    # gemspec allows mcp >= 0.13; those transports raise ArgumentError on
    # unknown keywords.
    k = kwargs({ "enabled" => true, "allowed_hosts" => ["app.example.com"] }, supported: OLD_MCP)

    refute k.key?(:allowed_hosts)
    refute k.key?(:dns_rebinding_protection)
  end

  def test_session_options_are_preserved
    stateful = kwargs({ "enabled" => true, "session_idle_timeout" => 900 })

    assert_equal false, stateful[:stateless]
    assert_equal 900, stateful[:session_idle_timeout]

    stateless = kwargs({ "enabled" => true, "stateless" => true })

    assert_equal true, stateless[:stateless]
    refute stateless.key?(:session_idle_timeout), "a stateless transport has no session to expire"
  end

  def test_allowed_hosts_defaults_to_empty
    assert_empty config_with({ "enabled" => true }).http_allowed_hosts
  end

  def test_allowed_hosts_are_normalized
    config = config_with({ "enabled" => true, "allowed_hosts" => ["App.Example.COM", " api.example.com "] })

    assert_equal ["app.example.com", "api.example.com"], config.http_allowed_hosts
  end
end
