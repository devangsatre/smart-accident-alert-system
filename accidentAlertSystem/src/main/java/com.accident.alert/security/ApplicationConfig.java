package com.accident.alert.security;

import com.accident.alert.repository.DriverRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.authentication.dao.DaoAuthenticationProvider;
import org.springframework.security.authentication.AuthenticationProvider;
import org.springframework.security.config.annotation.authentication.configuration.AuthenticationConfiguration;
import org.springframework.security.core.userdetails.User;
import org.springframework.security.core.userdetails.UserDetailsService;
import org.springframework.security.core.userdetails.UsernameNotFoundException;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;

/**
 * Authentication-related beans, deliberately kept OUT of SecurityConfig.
 *
 * Why: JwtAuthenticationFilter needs UserDetailsService, and SecurityConfig
 * needs JwtAuthenticationFilter. If UserDetailsService lived inside
 * SecurityConfig, those two beans would depend on each other and Spring
 * would refuse to start with a circular reference error. Splitting them
 * gives a clean one-way dependency:
 *
 *   ApplicationConfig  →  DriverRepository
 *   JwtAuthenticationFilter  →  ApplicationConfig's UserDetailsService
 *   SecurityConfig  →  JwtAuthenticationFilter + AuthenticationProvider
 */
@Configuration
@RequiredArgsConstructor
public class ApplicationConfig {

    private final DriverRepository driverRepository;

    @Bean
    public PasswordEncoder passwordEncoder() {
        return new BCryptPasswordEncoder();
    }

    /**
     * Loads a driver by email for Spring Security to check credentials against.
     * Deliberately NOT making the Driver entity implement UserDetails — that
     * would tie your domain entity to a Spring Security interface it has no
     * other reason to depend on.
     */
    @Bean
    public UserDetailsService userDetailsService() {
        return email -> driverRepository.findByEmail(email)
                .map(driver -> User.builder()
                        .username(driver.getEmail())
                        .password(driver.getPassword())
                        .authorities("ROLE_DRIVER")
                        .build())
                .orElseThrow(() -> new UsernameNotFoundException("No driver found with email: " + email));
    }

    @Bean
    public AuthenticationProvider authenticationProvider() {
        DaoAuthenticationProvider provider = new DaoAuthenticationProvider();
        provider.setUserDetailsService(userDetailsService());
        provider.setPasswordEncoder(passwordEncoder());
        return provider;
    }

    @Bean
    public AuthenticationManager authenticationManager(AuthenticationConfiguration config) throws Exception {
        return config.getAuthenticationManager();
    }
}