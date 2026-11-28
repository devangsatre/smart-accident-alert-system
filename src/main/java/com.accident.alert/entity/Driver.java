package com.accident.alert.entity;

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

    // One driver can have multiple accidents recorded
    @OneToMany(mappedBy = "driver", cascade = CascadeType.ALL, fetch = FetchType.LAZY)
    private List<Accident> accidents;

    // One driver can have multiple emergency contacts
    @OneToMany(mappedBy = "driver", cascade = CascadeType.ALL, fetch = FetchType.LAZY)
    private List<EmergencyContact> emergencyContacts;

    @PrePersist
    protected void onCreate() {
        registeredAt = LocalDateTime.now();
    }
}
