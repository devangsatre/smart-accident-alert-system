package com.accident.alert.security;

import lombok.RequiredArgsConstructor;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.authentication.AuthenticationProvider;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configuration.EnableWebSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.UsernamePasswordAuthenticationFilter;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.CorsConfigurationSource;
import org.springframework.web.cors.UrlBasedCorsConfigurationSource;

import java.util.List;

/**
 * Security setup: stateless JWT auth (no sessions/cookies — every request
 * carries its own token, which fits a mobile client much better than
 * session-based auth would).
 *
 * PUBLIC (no token required):
 *   POST /api/driver/register
 *   POST /api/auth/login
 *
 * EVERYTHING ELSE requires "Authorization: Bearer <token>" — including
 * accident report/respond, location updates, and emergency contacts.
 *
 * Authentication beans (UserDetailsService, PasswordEncoder,
 * AuthenticationProvider, AuthenticationManager) live in ApplicationConfig
 * to avoid a circular dependency with JwtAuthenticationFilter.
 */
@Configuration
@EnableWebSecurity
@RequiredArgsConstructor
public class SecurityConfig {

    private final JwtAuthenticationFilter jwtAuthenticationFilter;
    private final AuthenticationProvider authenticationProvider;

    /**
     * Answers 401 in the standard envelope when no usable token was presented.
     *
     * <p>Without this, Spring Security's default entry point
     * ({@code Http403ForbiddenEntryPoint}) treats "you sent no token" as
     * "you are not allowed" and answers <b>403</b> - the same code this service
     * returns for "that record is not yours". The app classifies a 401 as "sign
     * in again" and a 403 as "you may not do that", so an expired token was
     * silently misreported and the driver was never asked to log back in.
     */
    private final RestAuthenticationEntryPoint restAuthenticationEntryPoint;

    private static final String[] PUBLIC_ENDPOINTS = {
            "/api/driver/register",
            "/api/auth/login"
    };

    @Bean
    public SecurityFilterChain securityFilterChain(HttpSecurity http) throws Exception {
        http
                .csrf(csrf -> csrf.disable()) // no cookies/sessions involved, so CSRF protection doesn't apply here
                .cors(cors -> cors.configurationSource(corsConfigurationSource()))
                .sessionManagement(sm -> sm.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
                .authorizeHttpRequests(auth -> auth
                        .requestMatchers(PUBLIC_ENDPOINTS).permitAll()
                        .anyRequest().authenticated()
                )
                .exceptionHandling(ex -> ex.authenticationEntryPoint(restAuthenticationEntryPoint))
                .authenticationProvider(authenticationProvider)
                .addFilterBefore(jwtAuthenticationFilter, UsernamePasswordAuthenticationFilter.class);

        return http.build();
    }

    private CorsConfigurationSource corsConfigurationSource() {
        CorsConfiguration configuration = new CorsConfiguration();
        configuration.setAllowedOriginPatterns(List.of("*"));
        configuration.setAllowedMethods(List.of("GET", "POST", "PUT", "DELETE", "OPTIONS"));
        configuration.setAllowedHeaders(List.of("*"));

        UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();
        source.registerCorsConfiguration("/**", configuration);
        return source;
    }
}
