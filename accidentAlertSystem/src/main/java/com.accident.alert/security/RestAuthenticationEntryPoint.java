package com.accident.alert.security;

import com.accident.alert.dto.ApiResponse;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.web.AuthenticationEntryPoint;
import org.springframework.stereotype.Component;

import java.io.IOException;

/**
 * Answers an unauthenticated request with {@code 401} in the standard envelope.
 *
 * <h2>The defect this fixes</h2>
 *
 * Without an {@code AuthenticationEntryPoint} Spring Security falls back to
 * {@code Http403ForbiddenEntryPoint}, which treats "you sent no token" as
 * "you are not allowed". Every unauthenticated call - no {@code Authorization}
 * header, an expired token, a tampered one - therefore came back as <b>403</b>.
 *
 * <p>That is not cosmetic. 403 means "you are signed in but this is not yours"
 * and tells the client to stop trying; 401 means "your session is not usable"
 * and tells it to sign in again. The Flutter client classifies failures by
 * status code ({@code ApiFailureKind.unauthorized} on 401), so an expired token
 * arriving as 403 was reported to the driver as a permission problem and the app
 * never prompted for a fresh login.
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class RestAuthenticationEntryPoint implements AuthenticationEntryPoint {

    private final ObjectMapper objectMapper;

    @Override
    public void commence(
            HttpServletRequest request,
            HttpServletResponse response,
            AuthenticationException authException
    ) throws IOException {

        log.info("Rejecting unauthenticated request to {} {} - {}",
                request.getMethod(), request.getRequestURI(), authException.getMessage());

        response.setStatus(HttpStatus.UNAUTHORIZED.value());
        response.setContentType(MediaType.APPLICATION_JSON_VALUE);
        response.setCharacterEncoding("UTF-8");

        objectMapper.writeValue(response.getOutputStream(),
                ApiResponse.error(
                        "Sign in again. This request carried no valid session token."));
    }
}
