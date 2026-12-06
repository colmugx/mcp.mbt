///|
pub struct AuthConfig {
  authenticate : (String) -> @runtime.Principal?
  resource_metadata_url : String
  authorization_servers : Array[String]
  required_scopes : String?
  allowed_origins : Array[String]?
}

///|
pub fn AuthConfig::AuthConfig(
  authenticate~ : (String) -> @runtime.Principal?,
  resource_metadata_url~ : String,
  authorization_servers~ : Array[String] = [],
  required_scopes~ : String = "",
  allowed_origins~ : Array[String] = [],
) -> AuthConfig {
  let required_scopes = if required_scopes == "" {
    None
  } else {
    Some(required_scopes)
  }
  let allowed_origins = if allowed_origins.is_empty() {
    None
  } else {
    Some(allowed_origins)
  }
  {
    authenticate,
    resource_metadata_url,
    authorization_servers,
    required_scopes,
    allowed_origins,
  }
}

///|
pub(all) struct AuthenticatedRequest {
  message : String
  reply : @async.Queue[String]
  principal : @runtime.Principal?
  cancellation_token : @runtime.CancellationToken
}

///|
pub(all) struct DecodedHttpRequest {
  envelope : AuthenticatedRequest
  parsed : Json
}
