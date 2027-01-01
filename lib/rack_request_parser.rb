# frozen_string_literal: true

class RackRequestParser
  attr_reader :request

  def initialize(request)
    @request = request
  end

  def values_to_check
    param_values + header_values + cookie_values
  end

  private

  def param_values
    all_values(request.params)
  end

  def header_values
    header_values = []
    request.env.each do |key, value|
      header_values.push(value) if key.start_with? 'HTTP_'
    end
    header_values
  end

  def cookie_values
    request.cookies.values
  end

  def all_values(param)
    case param
    when Hash
      param.values.flat_map { |value| all_values(value) }
    when Array
      param.flat_map { |value| all_values(value) }
    else
      [param]
    end
  end
end
