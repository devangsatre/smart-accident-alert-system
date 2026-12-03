package com.accident.alert.controller;

import com.accident.alert.dto.ApiResponse;
import com.accident.alert.dto.AuthResponse;
import com.accident.alert.dto.LoginRequest;
import com.accident.alert.entity.Driver;
import com.accident.alert.repository.DriverRepository;
import com.accident.alert.security.JwtUtil;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.ResponseEntity;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.authentication.BadCredentialsException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.web.bind.annotation.*;

/**
 * Authentication Controller
 *
 * BASE URL: /api/auth
 *
 * Registration stays at POST /api/driver/register (unchanged endpoint,
 * now additionally requires a password field). This controller only
 * handles login.
 */
@Slf4j
@RestController
@RequestMapping("/api/auth")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class AuthController {

    private final AuthenticationManager authenticationManager;
    private final DriverRepository driverRepository;
    private final JwtUtil jwtUtil;

    @PostMapping("/login")
    public ResponseEntity<ApiResponse<AuthResponse>> login(@Valid @RequestBody LoginRequest request) {
        log.info("POST /api/auth/login → {}", request.getEmail());

        try {
            authenticationManager.authenticate(
                    new UsernamePasswordAuthenticationToken(request.getEmail(), request.getPassword())
            );
        } catch (BadCredentialsException e) {
            throw new BadCredentialsException("Invalid email or password");
        }

        Driver driver = driverRepository.findByEmail(request.getEmail())
                .orElseThrow(() -> new BadCredentialsException("Invalid email or password"));

        String token = jwtUtil.generateToken(driver.getId(), driver.getEmail());

        AuthResponse authResponse = AuthResponse.builder()
                .token(token)
                .tokenType("Bearer")
                .driverId(driver.getId())
                .name(driver.getName())
                .email(driver.getEmail())
                .build();

        log.info("✅ Login successful for driver ID: {}", driver.getId());
        return ResponseEntity.ok(ApiResponse.success("Login successful", authResponse));
    }
}