package com.accident.alert.entity;


import jakarta.persistence.*;
import jakarta.validation.constraints.*;

import lombok.*;
import java.time.LocalDateTime;


@Entity
@Table(name = "emergency_contacts")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class EmergencyContact {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "driver_id", nullable = false)
    private Driver driver;

    @NotBlank(message = "Contact name is required")
    @Column(name = "contact_name", nullable = false)
    private String contactName;

    @NotBlank(message = "Contact phone is required")
    @Pattern(regexp = "^[0-9]{10}$", message = "Phone must be 10 digits")
    @Column(name = "contact_phone", nullable = false)
    private String contactPhone;

    @Column(name = "contact_email")
    @Email(message = "Invalid email format")
    private String contactEmail;

    // Relationship: family, friend, colleague, doctor
    @Column(name = "relationship")
    private String relationship;

    // Priority order: 1 = first to be notified
    @Column(name = "priority")
    @Builder.Default
    private Integer priority = 1;

    @Column(name = "is_active")
    @Builder.Default
    private Boolean isActive = true;

    @Column(name = "added_at")
    @Builder.Default
    private LocalDateTime addedAt = LocalDateTime.now();

    @PrePersist
    protected void onCreate() {
        addedAt = LocalDateTime.now();
    }
}
