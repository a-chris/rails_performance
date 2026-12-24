require "test_helper"

class TraceExtensionsTest < ActiveSupport::TestCase
  class FakeLogSubscriber
    attr_reader :received_event

    def sql(event)
      @received_event = event
    end
  end

  class NotificationsLogSubscriber < FakeLogSubscriber
    prepend RailsPerformance::Extensions::Db
  end

  class StructuredLogSubscriber < FakeLogSubscriber
    prepend RailsPerformance::Extensions::StructuredDb
  end

  class FakeViewLogSubscriber
    def info
      yield
    end
  end

  class ViewLogSubscriber < FakeViewLogSubscriber
    prepend RailsPerformance::Extensions::View
  end

  setup do
    RailsPerformance::CurrentRequest.cleanup
  end

  teardown do
    RailsPerformance::CurrentRequest.cleanup
  end

  test "Db traces a Notifications event and calls super" do
    RailsPerformance::CurrentRequest.current
    subscriber = NotificationsLogSubscriber.new
    event = ActiveSupport::Notifications::Event.new("sql.active_record", 0, 0.0125, "1", {sql: "SELECT 1"})

    subscriber.sql(event)

    tracing = RailsPerformance::CurrentRequest.current.tracings.sole
    assert_equal({group: :db, duration: 12.5, sql: "SELECT 1"}, tracing.except(:time))
    assert_same event, subscriber.received_event
  end

  test "StructuredDb traces a Hash event and calls super" do
    RailsPerformance::CurrentRequest.current
    subscriber = StructuredLogSubscriber.new
    event = {name: "active_record.sql", payload: {sql: "SELECT 1", duration_ms: 12.5}}

    subscriber.sql(event)

    tracing = RailsPerformance::CurrentRequest.current.tracings.sole
    assert_equal({group: :db, duration: 12.5, sql: "SELECT 1"}, tracing.except(:time))
    assert_same event, subscriber.received_event
  end

  test "a real query is traced through ActiveRecord::LogSubscriber" do
    RailsPerformance::CurrentRequest.current
    ActiveRecord::Base.connection.select_value("SELECT 1")

    tracings = RailsPerformance::CurrentRequest.current.tracings
    assert(tracings.any? { |tracing| tracing[:group] == :db && tracing[:sql] == "SELECT 1" })
  end

  test "Db does not create or trace into a request context outside a request" do
    subscriber = NotificationsLogSubscriber.new
    event = ActiveSupport::Notifications::Event.new("sql.active_record", 0, 0.0125, "1", {sql: "SELECT 1"})

    subscriber.sql(event)

    assert_nil RailsPerformance::CurrentRequest.existing
    assert_same event, subscriber.received_event
  end

  test "View does not create or trace into a request context outside a request" do
    subscriber = ViewLogSubscriber.new

    assert_equal "rendered", subscriber.info { "rendered" }
    assert_nil RailsPerformance::CurrentRequest.existing
  end

  test "CurrentRequest.trace does nothing without an active request context" do
    RailsPerformance::CurrentRequest.trace({group: :db, sql: "SELECT 1"})

    assert_nil RailsPerformance::CurrentRequest.existing
  end

  test "SQL on a background thread does not create a request context" do
    thread = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        ActiveRecord::Base.connection.select_value("SELECT 1")
      end
      Thread.current[:rp_current_request]
    end

    assert_nil thread.value
  end

  test "the non-debug SQL subscription does not create a request context" do
    logger = ActiveRecord::LogSubscriber.logger
    original_level = logger&.level
    logger&.level = Logger::WARN

    thread = Thread.new do
      ActiveSupport::Notifications.instrument("sql.active_record", sql: "SELECT 1", name: "SQL") {}
      Thread.current[:rp_current_request]
    end

    assert_nil thread.value
  ensure
    logger&.level = original_level if original_level
  end

  test "the non-debug SQL subscription records into an active request context" do
    logger = ActiveRecord::LogSubscriber.logger
    original_level = logger&.level
    logger&.level = Logger::INFO
    RailsPerformance::CurrentRequest.current

    ActiveSupport::Notifications.instrument("sql.active_record", sql: "SELECT 1", name: "SQL") {}

    assert_equal "SELECT 1", RailsPerformance::CurrentRequest.current.tracings.sole[:sql]
  ensure
    logger&.level = original_level if original_level
  end

  test "debug logging records each query once" do
    logger = ActiveRecord::LogSubscriber.logger
    original_level = logger&.level
    logger&.level = Logger::DEBUG
    RailsPerformance::CurrentRequest.current

    ActiveRecord::Base.connection.select_value("SELECT 1")

    tracings = RailsPerformance::CurrentRequest.current.tracings.select { |t| t[:group] == :db && t[:sql] == "SELECT 1" }
    assert_equal 1, tracings.size
  ensure
    logger&.level = original_level if original_level
  end

  test "middleware starts a request context and cleans it up" do
    middleware = RailsPerformance::Rails::MiddlewareTraceStorerAndCleanup.new(->(_env) {
      assert RailsPerformance::CurrentRequest.existing, "request context should exist while the app runs"
      [200, {}, ["ok"]]
    })

    response = middleware.call(Rack::MockRequest.env_for("/"))

    assert_equal [200, {}, ["ok"]], response
    assert_nil RailsPerformance::CurrentRequest.existing
    assert_equal false, RailsPerformance.skip
  end

  test "middleware cleans up the request context when the app raises" do
    middleware = RailsPerformance::Rails::MiddlewareTraceStorerAndCleanup.new(->(_env) { raise "boom" })

    assert_raises(RuntimeError) do
      middleware.call(Rack::MockRequest.env_for("/"))
    end

    assert_nil RailsPerformance::CurrentRequest.existing
    assert_equal false, RailsPerformance.skip
  end
end
