package com.campusflow.backend.security;
import com.campusflow.backend.user.AccountService;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
@Configuration
public class AdminBootstrap {
    @Bean
    @ConditionalOnProperty(name="campusflow.admin.bootstrap", havingValue="true")
    ApplicationRunner bootstrapAdmin(AccountService accounts,
        @Value("${CAMPUSFLOW_ADMIN_EMAIL}") String email,
        @Value("${CAMPUSFLOW_ADMIN_PASSWORD}") String password) {
        return args -> accounts.bootstrapAdmin(email, password);
    }
}
