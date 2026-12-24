module RailsPerformance
  module Extensions
    module View
      # in env
      # this works if config.log_level = :info
      def info(&block)
        CurrentRequest.trace({
          group: :view,
          message: block.call
        })
        super
      end
    end
  end
end

module RailsPerformance
  module Extensions
    module Db
      # in env
      # this works if config.log_level = :info
      def self.subscribe
        ActiveSupport::Notifications.subscribe("sql.active_record") do |event|
          # LogSubscriber already traces at :debug; record there to avoid
          # tracing every query twice.
          next if ActiveRecord::LogSubscriber.logger&.debug?

          CurrentRequest.trace({
            group: :db,
            duration: event.duration.round(2),
            sql: event.payload[:sql]
          })
        end
      end

      # in env
      # this works if config.log_level = :debug
      def sql(event)
        CurrentRequest.trace({
          group: :db,
          duration: event.duration.round(2),
          sql: event.payload[:sql]
        })
        super
      end
    end
  end
end

module RailsPerformance
  module Extensions
    module StructuredDb
      # Rails 8.2+ passes a Hash event from ActiveSupport::EventReporter
      # this works if config.log_level = :debug
      def sql(event)
        payload = event[:payload]

        CurrentRequest.trace({
          group: :db,
          duration: payload[:duration_ms].round(2),
          sql: payload[:sql]
        })
        super
      end
    end
  end
end
