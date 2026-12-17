/// Thrown when the backend rejects a request with 401 Unauthorized,
/// indicating the user's session/token has expired and they must
/// sign in again.
class AuthExpiredException implements Exception {
  @override
  String toString() => 'AuthExpiredException: Session expired (401)';
}
