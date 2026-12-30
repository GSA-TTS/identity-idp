# frozen_string_literal: true

module NDS
  # Numbered step cards on MFA setup pages (the design system's setup-steps
  # docs): an `ol.setup-steps` of NDS cards, each led by a single-item numbered
  # heading and an optional description, followed by the step's content.
  #
  #   render NDS::SetupStepsComponent.new do |steps|
  #     steps.with_step(heading: 'Enter a nickname') { render NDS::InputComponent.new(...) }
  #     steps.with_step(heading: 'Scan your card', description: '...')
  #   end
  class SetupStepsComponent < BaseComponent
    renders_many :steps, ->(heading:, description: nil) do
      @step_count = (@step_count || 0) + 1
      StepComponent.new(number: @step_count, heading:, description:)
    end

    attr_reader :tag_options

    def initialize(**tag_options)
      @tag_options = tag_options
    end

    def call
      content_tag(:ol, **tag_options, class: ['setup-steps', *tag_options[:class]]) do
        safe_join(steps.map { |step| content_tag(:li, step) })
      end
    end

    class StepComponent < BaseComponent
      attr_reader :number, :heading, :description

      def initialize(number:, heading:, description: nil)
        @number = number
        @heading = heading
        @description = description
      end

      def call
        render NDS::CardComponent.new do
          safe_join([header, content].compact)
        end
      end

      private

      def header
        tag.div(class: 'card__stack') do
          safe_join(
            [
              tag.ol(
                tag.li(heading, class: 'text-body-emphasis'),
                class: 'usa-list setup-steps__heading',
                start: number,
              ),
              description.presence && tag.p(description, class: 'card__description'),
            ].compact,
          )
        end
      end
    end
  end
end
