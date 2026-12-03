package com.accident.alert.security;

/**
 * The driver a request is authenticated <em>as</em>.
 *
 * <p>Carried on the {@code Authentication} as its details, put there by
 * {@link JwtAuthenticationFilter} from the token's {@code driverId} claim. The
 * claim is signed, so it cannot be forged by the caller, and reading it costs no
 * database round trip.
 *
 * <p>This exists because the JWT's subject is the driver's email, which every
 * endpoint would otherwise have to resolve to an id before it could tell "you"
 * from "someone else" - and ANALYSIS.md F5 is exactly the class of bug that
 * appears when an endpoint skips that check and trusts the id in the URL.
 */
public record AuthenticatedDriver(Long id) {
}
