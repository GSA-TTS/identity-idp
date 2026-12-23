RSpec.shared_examples 'an implemented DocAuth::Request' do
  it 'implements metric_name' do
    expect { subject.send(:metric_name) }.not_to raise_error(NotImplementedError)
  end

  it 'implements endpoint' do
    expect { subject.send(:endpoint) }.not_to raise_error(NotImplementedError)
  end

  it 'implements request_headers' do
    expect { subject.send(:request_headers) }.not_to raise_error(NotImplementedError)
  end

  it 'implements handle_invalid_response_hook' do
    expect { subject.send(:handle_invalid_response_hook) }.not_to raise_error(NotImplementedError)
  end

  it 'implements handle_http_response' do
    expect { subject.send(:handle_http_response) }.not_to raise_error(NotImplementedError)
  end
end

RSpec.shared_examples 'an implemented GET DocAuth::Request' do
  it 'returns "get" for the http_method' do
    expect(subject.send(:http_method)).to eq(:get)
  end

  it_behaves_like 'an implemented DocAuth::Request'
end

RSpec.shared_examples 'an implemented POST DocAuth::Request' do
  it 'returns "post" for the http_method' do
    expect(subject.send(:http_method)).to eq(:post)
  end

  it 'implements body' do
    expect { subject.send(:body) }.not_to raise_error(NotImplementedError)
  end

  it_behaves_like 'an implemented DocAuth::Request'
end
