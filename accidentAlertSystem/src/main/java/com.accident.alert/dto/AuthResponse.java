package com.accident.alert.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Getter;
import lombok.NoArgsConstructor;

/**
 * Returned on a successful login. The Flutter app should store `token`
 * (in flutter_secure_storage) and attach it as "Authorization: Bearer <token>"
 * on every subsequent request.
 */
@Getter
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class AuthResponse {
    private String token;
    private String tokenType;
    private Long driverId;
    private String name;
    private String email;
}