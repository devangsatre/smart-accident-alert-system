package com.accident.alert.entity;

import com.fasterxml.jackson.annotation.JsonIgnore;
import jakarta.persistence.*;
import jakarta.validation.constraints.*;

import lombok.*;
import java.time.LocalDateTime;
import java.util.List;

@Entity
@Table(name = "drivers")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class Driver {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @NotBlank(message = "Name is required")
    @Column(nullable = false)
    private String name;

    @NotBlank(message = "Email is required")
    @Email(message = "Invalid email format")
    @Column(nullable = false, unique = true)
    private String email;

    // BCrypt-hashed password. @JsonIgnore is critical here — without it,
    // this hash would be serialized right into every ApiResponse<Driver>
    // (register, getById, getAll, etc.), leaking it to any API caller.
    @JsonIgnore
    @NotBlank(message = "Password is required")
    @Column(nullable = false)
    private String password;

    @NotBlank(message = "Phone number is required")
    @Pattern(regexp = "^[0-9]{10}$", message = "Phone must be 10 digits")
    @Column(nullable = false, unique = true)
    private String phone;

    @NotBlank(message = "Device ID is required")
    @Column(name = "device_id", nullable = false, unique = true)
    private String deviceId;  // Mobile/IoT device identifier

    @Column(name = "vehicle_number")
    private String vehicleNumber;

    @Column(name = "blood_group")
    private String bloodGroup;

    @Column(name = "is_active")
    @Builder.Default
    private Boolean isActive = true;

    @Column(name = "registered_at")
    @Builder.Default
    private LocalDateTime registeredAt = LocalDateTime.now();

    /**
     * The driver's accidents.
     *
     * <p>{@code @JsonIgnore} is what closes the driver half of ANALYSIS.md F1.
     * This collection is {@code FetchType.LAZY} and
     * {@code spring.jpa.open-in-view=false} closes the session before Jackson
     * runs, so serialising it threw
     * {@code failed to lazily initialize a collection of role:
     * Driver.accidents: could not initialize proxy - no Session} and every
     * driver endpoint answered 500.
     *
     * <p>The accident and contact endpoints were fixed by returning DTOs
     * instead. This annotation covers the driver endpoints, where the
     * collections were never wanted in the response anyway - a driver's profile
     * is not the place to inline their whole accident history, and doing so
     * would also have leaked other people's contact details through it.
     */
    @JsonIgnore
    @OneToMany(mappedBy = "driver", cascade = CascadeType.ALL, fetch = FetchType.LAZY)
    private List<Accident> accidents;

    /** Ignored for the same reason as {@link #accidents}. */
    @JsonIgnore
    @OneToMany(mappedBy = "driver", cascade = CascadeType.ALL, fetch = FetchType.LAZY)
    private List<EmergencyContact> emergencyContacts;

    @PrePersist
    protected void onCreate() {
        registeredAt = LocalDateTime.now();
    }
}
