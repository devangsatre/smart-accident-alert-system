package com.accident.alert.security;

import com.accident.alert.dto.ApiResponse;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.SerializationFeature;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.authentication.BadCredentialsException;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * The unauthenticated answer is 401, in the standard envelope.
 *
 * <h2>The defect this pins down</h2>
 *
 * <p>An integration run reported "no-token access was rejected with HTTP 403".
 * That was not a missing security rule - {@code SecurityConfig} already required
 * authentication everywhere except register and login. It was Spring Security's
 * default entry point: {@code Http403ForbiddenEntryPoint}, which answers 403 to a
 * request that presented no token at all.
 *
 * <p>The consequence is on the client, not the server. The Flutter app maps a
 * 401 to {@code ApiFailureKind.unauthorized} ("sign in again") and a 403 to
 * "you may not do that". With 403 arriving for an expired token, the driver was
 * told they were not allowed to use their own account, and nothing in the app
 * ever offered a login. That distinction is why this class exists.
 *
 * <p>Asserted without a Spring context: the entry point is a single method whose
 * whole contract is the status, the content type and the body. A full context
 * would test Spring's wiring of it rather than the answer it gives.
 */
@DisplayName("RestAuthenticationEntryPoint")
class RestAuthenticationEntryPointTest {

    /**
     * The mapper Spring Boot hands this entry point in production, reproduced.
     *
     * <p>{@code ApiResponse.timestamp} is a {@link java.time.LocalDateTime}, and a
     * bare {@code ObjectMapper} refuses to write one - it needs the JSR-310
     * module, which Spring Boot registers automatically. Building the entry
     * point with {@code new ObjectMapper()} made this class fail on a test-setup
     * detail instead of exercising the entry point, so the mapper here is
     * configured the way the running application configures it.
     */
    private static ObjectMapper jsonMapper() {
        return new ObjectMapper()
                .registerModule(new JavaTimeModule())
                .disable(SerializationFeature.WRITE_DATES_AS_TIMESTAMPS);
    }

    private final RestAuthenticationEntryPoint entryPoint =
            new RestAuthenticationEntryPoint(jsonMapper());

    @Test
    @DisplayName("answers 401, not 403, when no token was presented")
    void answers401() throws Exception {
        MockHttpServletResponse response = new MockHttpServletResponse();
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/api/accident/all");

        entryPoint.commence(request, response, new BadCredentialsException("no token"));

        assertEquals(401, response.getStatus(),
                "A missing or unusable token is a 401. Answering 403 makes an expired "
                        + "session indistinguishable from a permission failure, and the app "
                        + "never prompts for a fresh login.");
    }

    @Test
    @DisplayName("answers JSON in the standard envelope so the app's error mapping reads it")
    void answersStandardEnvelope() throws Exception {
        MockHttpServletResponse response = new MockHttpServletResponse();
        MockHttpServletRequest request = new MockHttpServletRequest("POST", "/api/accident/report");

        entryPoint.commence(request, response, new BadCredentialsException("expired"));

        assertNotNull(response.getContentType());
        assertTrue(response.getContentType().contains("application/json"),
                "The client parses every failure as the ApiResponse envelope; an HTML "
                        + "error page would be an unreadable failure.");

        ApiResponse<?> body = jsonMapper()
                .readValue(response.getContentAsString(), ApiResponse.class);

        assertFalse(body.isSuccess());
        assertTrue(body.getMessage().toLowerCase().contains("sign in"),
                "The message must tell the driver what to do: " + body.getMessage());
    }

    @Test
    @DisplayName("does not leak the exception's own text to the client")
    void doesNotLeakInternals() throws Exception {
        MockHttpServletResponse response = new MockHttpServletResponse();
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/api/driver/1");

        entryPoint.commence(request, response,
                new BadCredentialsException("internal: hmac key id=9f3a2c leaked"));

        assertFalse(response.getContentAsString().contains("hmac"),
                "The body is shown in the app; internal exception text belongs in the log.");
    }
}
