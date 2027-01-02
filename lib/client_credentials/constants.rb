# frozen_string_literal: true

module ClientCredentials
  module Constants
    # RFC 6749 §4.4
    GRANT_TYPE = 'client_credentials'
    # RFC 7523 §2.2
    CLIENT_ASSERTION_TYPE = 'urn:ietf:params:oauth:client-assertion-type:jwt-bearer'
    # RFC 9068 §2.1: the `typ` header of a JWT access token
    ACCESS_TOKEN_JWT_TYPE = 'at+jwt'
    # RFC 6749 Appendix A.4: scope-token = 1*( %x21 / %x23-5B / %x5D-7E )
    SCOPE_TOKEN_PATTERN = /\A[\x21\x23-\x5B\x5D-\x7E]+\z/
  end
end
