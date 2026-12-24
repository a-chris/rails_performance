module RailsPerformance
  class CurrentRequest
    attr_reader :request_id, :tracings, :ignore
    attr_accessor :data
    attr_accessor :record

    def self.init
      Thread.current[:rp_current_request] ||= CurrentRequest.new(SecureRandom.hex(16))
    end

    def self.current
      CurrentRequest.init
    end

    # The request context already started for this thread, if any.
    # Unlike .current it never creates one: a background thread that only emits
    # SQL/view notifications must not build a context it will never clean up.
    def self.existing
      Thread.current[:rp_current_request]
    end

    # Records a trace only when a context was explicitly started for the
    # current thread (HTTP middleware, Grape, ...).
    def self.trace(options = {})
      existing&.trace(options)
    end

    def self.cleanup
      RailsPerformance.log "----------------------------------------------------> CurrentRequest.cleanup !!!!!!!!!!!! -------------------------\n\n"
      RailsPerformance.skip = false
      Thread.current[:rp_current_request] = nil
    end

    def initialize(request_id)
      @request_id = request_id
      @tracings = []
      @ignore = Set.new
      @data = nil
      @record = nil
    end

    def trace(options = {})
      @tracings << options.merge(time: RailsPerformance::Utils.time.to_i)
    end
  end
end
