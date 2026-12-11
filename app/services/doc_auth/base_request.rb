# frozen_string_literal: true

class DocAuth::BaseRequest
  def fetch
    http_response = send_http_request

    return handle_invalid_response(http_response) unless successful_response?(http_response)

    handle_http_response(http_response)
  rescue Faraday::ConnectionFailed, Faraday::TimeoutError, Faraday::SSLError => e
    handle_connection_error(exception: e)
  end

  private

  def send_http_request
    case http_method.downcase.to_sym
    when :post
      send_http_post_request
    when :get
      send_http_get_request
    else
      raise NotImplementedError.new("HTTP method #{http_method} not implemented")
    end
  end

  def http_method
    :get
  end

  def send_http_post_request
    faraday_connection.post do |req|
      req.options.context = { service_name: metric_name }
      req.body = body
    end
  end

  def send_http_get_request
    faraday_connection.get do |req|
      req.options.context = { service_name: metric_name }
    end
  end

  def faraday_connection
    connection(retry_options)
  end

  def connection(retry_options)
    Faraday.new(url: endpoint, headers: request_headers) do |conn|
      conn.request :retry, retry_options
      conn.request :instrumentation, name: 'request_metric.faraday'
      conn.adapter :net_http
      conn.options.timeout = timeout
    end
  end

  def retry_options
    {
      max: max_retries,
      interval: 0.05,
      interval_randomness: 0.5,
      backoff_factor: 2,
      methods: %i[get],
      retry_statuses: [404, 500],
      retry_if: lambda do |env, exception|
        env[:method] == :post && !exception.is_a?(Faraday::RetriableResponse)
      end,
      retry_block: lambda do |env:, options:, retry_count:, exception:, will_retry_in:|
        NewRelic::Agent.notice_error(exception, custom_params: { retry: retry_count })
      end,
    }
  end

  def metric_name
    raise NotImplementedError
  end

  def body
    raise NotImplementedError
  end

  def max_retries
    2
  end

  def endpoint
    raise NotImplementedError
  end

  def request_headers
    raise NotImplementedError
  end

  def timeout
    10
  end

  def successful_response?(response)
    response.success?
  end

  def handle_invalid_response(http_response)
    exception, response_body = proccess_invalid_response(http_response)
    handle_invalid_response_hook(exception:, response_body:, http_response:)
  end

  def proccess_invalid_response(http_response)
    message = [
      self.class.name,
      'Unexpected HTTP response',
      http_response.status,
    ].join(' ')
    exception = request_error(message, http_response.status)

    response_body = begin
      http_response.body.present? ? JSON.parse(http_response.body) : {}
    rescue JSON::JSONError
      {}
    end

    return exception, response_body
  end

  def request_error(message, error_code)
    DocAuth::RequestError.new(message, error_code)
  end

  def handle_invalid_response_hook(exception:, response_body: nil, http_response: nil)
    raise NotImplementedError
  end

  def handle_connection_error(exception:)
    NewRelic::Agent.notice_error(exception)
    DocAuth::Response.new(
      success: false,
      errors: { network: true },
      exception: exception,
    )
  end

  def handle_http_response(_response)
    raise NotImplementedError
  end
end
