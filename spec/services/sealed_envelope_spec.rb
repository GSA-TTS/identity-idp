# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SealedEnvelope do
  let(:agency_key) { new_sealing_key }
  let(:phone_key) { new_sealing_key }
  let(:context) do
    described_class.reply_context(
      agency: 'urn:gov:example:forms', recipient: 'person', reply: 'form/claim/1', device: 'phone',
    )
  end
  let(:body) { { 'record' => { 'name' => 'Zoë', 'pay' => 180.5, 'html' => '<b>&</b>' } } }
  let(:sender) { public_jwk_for(phone_key) }
  let(:envelope) do
    described_class.seal(
      body, recipient: public_jwk_for(agency_key), signing_key: phone_key, context:
    )
  end

  describe '.seal' do
    it 'makes an envelope only the recipient can open' do
      expect(open_sealed_envelope(envelope, private_key: agency_key, context:)).to eq(body)
      expect { open_sealed_envelope(envelope, private_key: new_sealing_key, context:) }
        .to raise_error(OpenSSL::Cipher::CipherError)
    end

    it 'does not open for another context' do
      other = described_class.reply_context(
        agency: 'urn:gov:example:forms', recipient: 'person', reply: 'form/claim/2',
        device: 'phone'
      )

      expect { open_sealed_envelope(envelope, private_key: agency_key, context: other) }
        .to raise_error(OpenSSL::Cipher::CipherError)
    end

    it 'never makes the same envelope twice' do
      again = described_class.seal(
        body, recipient: public_jwk_for(agency_key), signing_key: phone_key, context:
      )

      %i[epk salt iv ct sig].each { |part| expect(again[part]).to_not eq(envelope[part]) }
    end

    it 'shows nothing of the body' do
      expect(envelope.to_json).to_not include('180.5')
      expect(envelope.keys).to eq(%i[v epk salt iv ct sig])
    end

    it 'refuses a key that is not a point on the curve' do
      jwk = public_jwk_for(agency_key)
      jwk[:y] = jwk[:x]

      expect { described_class.seal(body, recipient: jwk, signing_key: phone_key, context:) }
        .to raise_error(described_class::InvalidKeyError)
    end
  end

  describe '.authentic?' do
    it 'is true for what the sender signed for this context' do
      expect(described_class.authentic?(envelope, sender:, context:)).to eq(true)
      expect(described_class.authentic?(envelope.stringify_keys, sender:, context:)).to eq(true)
    end

    # r and s are padded to 32 bytes, and about one signature in 128 has a half that needs it.
    it 'holds for many signatures' do
      public_key = public_jwk_for(agency_key)
      300.times do
        sealed = described_class.seal(
          {}, recipient: public_key, signing_key: phone_key, context:
        )
        expect(described_class.authentic?(sealed, sender:, context:)).to eq(true)
      end
    end

    it 'is false for another sender or another context' do
      other = described_class.notice_context(
        agency: 'urn:gov:example:forms', recipient: 'person', category: 'status',
        template: 'form/claim/1', device: 'phone'
      )

      expect(
        described_class.authentic?(envelope, sender: public_jwk_for(new_sealing_key), context:),
      ).to eq(false)
      expect(described_class.authentic?(envelope, sender:, context: other)).to eq(false)
    end

    it 'is false once any part has changed' do
      other = described_class.seal(
        body, recipient: public_jwk_for(agency_key), signing_key: phone_key, context:
      )

      %i[epk salt iv ct sig].each do |part|
        changed = envelope.merge(part => other[part])
        expect(described_class.authentic?(changed, sender:, context:)).to eq(false)
      end
    end

    it 'is false for a sender that is not a P-256 key' do
      [nil, {}, 'key', [1], [1, 'key'], { kty: 'RSA' }, sender.merge(crv: 'P-384')].each do |bad|
        expect(described_class.authentic?(envelope, sender: bad, context:)).to eq(false)
      end
    end
  end

  describe '.well_formed?' do
    it 'takes a whole envelope and nothing else' do
      expect(described_class.well_formed?(envelope)).to eq(true)

      [
        nil,
        'text',
        [1],
        [[1, 2]],
        envelope.to_a,
        {},
        envelope.except(:sig),
        envelope.merge(note: 'plain text'),
        envelope.merge(v: 2),
        envelope.merge(epk: envelope[:epk].first(40)),
        envelope.merge(epk: "A#{envelope[:epk][1..]}"),
        envelope.merge(salt: ''),
        envelope.merge(iv: envelope[:salt]),
        envelope.merge(ct: 'AAAA'),
        envelope.merge(ct: 'not base64url!'),
        envelope.merge(ct: { 'a' => 1 }),
        envelope.merge(sig: "#{envelope[:sig]}=="),
      ].each { |bad| expect(described_class.well_formed?(bad)).to eq(false), bad.inspect }
    end
  end

  describe '.digest' do
    it 'changes with any part and not with how the envelope was written' do
      expect(described_class.digest(envelope.to_a.reverse.to_h.stringify_keys))
        .to eq(described_class.digest(envelope))
      %i[epk salt iv ct sig].each do |part|
        expect(described_class.digest(envelope.merge(part => 'AAAA')))
          .to_not eq(described_class.digest(envelope))
      end
    end
  end

  describe '.public_jwk' do
    it 'drops everything but the public point' do
      jwk = JWT::JWK.new(agency_key, {}, include_private: true).export(include_private: true)

      expect(jwk).to have_key(:d)
      expect(described_class.public_jwk(jwk)).to eq(public_jwk_for(agency_key).stringify_keys)
    end
  end

  describe '.thumbprint' do
    it 'is the RFC 7638 thumbprint' do
      jwk = public_jwk_for(agency_key)

      expect(described_class.thumbprint(jwk)).to eq(DpopProofForm.thumbprint(agency_key))
      expect(described_class.thumbprint(jwk.merge(kid: 'other', use: 'enc')))
        .to eq(described_class.thumbprint(jwk))
    end
  end

  describe 'contexts' do
    it 'are the lines the app and the browser write' do
      expect(
        described_class.reply_context(agency: 'a', recipient: 'b', reply: 'c', device: 'd'),
      ).to eq("login-notify/reply/1\na\nb\nc\nd")
      expect(
        described_class.notice_context(
          agency: 'a', recipient: 'b', category: 'c', template: 'd', device: 'e',
        ),
      ).to eq("login-notify/1\na\nb\nc\nd\ne")
    end

    it 'refuse a part that is blank or could be read as two lines' do
      [nil, '', "c\nd", "c\r"].each do |reply|
        expect { described_class.reply_context(agency: 'a', recipient: 'b', reply:, device: 'd') }
          .to raise_error(ArgumentError)
      end
    end
  end

  # Sealed by `notify/envelope.mjs` in slavingia/gsa with Web Crypto. The keys are for this test.
  describe 'an envelope the app made' do
    let(:agency_key) do
      JWT::JWK.new(
        {
          kty: 'EC',
          crv: 'P-256',
          x: 'CexekX8GwJxxoAFhGf55oGdFKUeELAvXC4Ja9XjXNBI', # pragma: allowlist secret
          y: '96U_wEkYeMvTk6jofgFUpFBXGWY41S7wurNDT8aJZdk', # pragma: allowlist secret
          d: 'SUVAk6LSpLnvsYB5tNclMnVUWGoiVeEbq-0CgG_l1dU', # pragma: allowlist secret
        },
      ).signing_key
    end
    let(:sender) do
      {
        kty: 'EC',
        crv: 'P-256',
        x: 'XiguLf9VrRUHtBsrDgyLaEsv6gTnSlQvARg2NVkNGxM', # pragma: allowlist secret
        y: 'PU7AVp1mDDXtjrIco3V_42mCV4a3j9rXpkvfTsa6kQQ', # pragma: allowlist secret
      }
    end
    let(:context) do
      described_class.reply_context(
        agency: 'urn:gov:example:forms',
        recipient: 'b2d2d115-1d7e-4579-b9d6-f8e84f4f56ca',
        reply: 'form/claim/1',
        device: 'phone-1',
      )
    end
    let(:envelope) do
      {
        v: 1,
        epk: 'BObT9RkRQYSKlbgyCTSRAnT6GOaXMphzmu59cvsd-nvlaIOI8AhRlIwKKEgspI-oEn9BbhcBOXajcMQLe9-' \
             'JTN4',
        salt: 'C9J5drQ0yc_panwbf6QVZw',
        iv: 'bPMcsiLDKgKte_iO',
        ct: 'WpUfnLiTAp_zok7wLgzduKFbaFa2xlE4cC3iBwK8WBJAM0uGg_NRk4r25LVuZsueHQEQbWa03cWzc33KiPqi' \
            'c7A_E9_zW8qd',
        sig: '7hBUaqnjWgctJZ5m_nY1Fhs4qubZXPb5mbq53LmFmjXnTnlA3c998kw3-g5ajkRGipGCKaaVkaFUsdiWE3z' \
             'ITg',
      }
    end

    it 'is authentic and opens' do
      expect(described_class.authentic?(envelope, sender:, context:)).to eq(true)
      expect(open_sealed_envelope(envelope, private_key: agency_key, context:)).to eq(body)
    end
  end
end
