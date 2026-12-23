# frozen_string_literal: true

class IconListComponent < BaseComponent
  renders_many :items, ->(**kwargs, &block) do
    IconListItemComponent.new(icon:, color:, **kwargs, &block)
  end

  attr_reader :icon, :size, :color, :tag_options

  def initialize(icon: nil, size: 'md', color: nil, **tag_options)
    @icon = icon
    @size = size
    @color = color
    @tag_options = tag_options
  end

  def css_class
    classes = ['usa-icon-list', *tag_options[:class]]
    classes << ["usa-icon-list--size-#{size}"] if size
    classes
  end

  class IconListItemComponent < BaseComponent
    attr_reader :icon, :color, :tag_options

    def initialize(icon:, color:, **tag_options)
      @icon = icon
      @color = color
      @tag_options = tag_options
    end

    def icon_css_class
      classes = ['usa-icon-list__icon']
      classes << "text-#{color}" if color
      classes
    end

    # NDS bucket: design-system icon (sized by the design system's
    # `.usa-icon-list .usa-icon-list__icon .usa-icon`). Legacy: USWDS icon.
    def icon_component
      if nds_layout?
        NDS::IconComponent.new(icon:, size: 16)
      else
        IconComponent.new(icon:)
      end
    end

    private

    # Mirrors NDSBucketResolvable#nds_bucket?: legacy when the bucket can't be
    # resolved (mailers, isolated renders without an auth context).
    def nds_layout?
      helpers.respond_to?(:nds_layout?) && helpers.nds_layout?
    rescue Devise::MissingWarden
      false
    end
  end
end
