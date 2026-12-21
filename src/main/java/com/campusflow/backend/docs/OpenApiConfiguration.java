package com.campusflow.backend.docs;

import io.swagger.v3.oas.models.Components;
import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.Operation;
import io.swagger.v3.oas.models.info.Info;
import io.swagger.v3.oas.models.responses.ApiResponse;
import io.swagger.v3.oas.models.responses.ApiResponses;
import io.swagger.v3.oas.models.security.SecurityRequirement;
import io.swagger.v3.oas.models.security.SecurityScheme;
import io.swagger.v3.oas.models.servers.Server;
import org.springdoc.core.customizers.OpenApiCustomizer;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import java.util.List;
import java.util.Map;

@Configuration
public class OpenApiConfiguration {
    enum Access { PUBLIC, USER, ADMIN, DEVICE }
    record Rule(Access access, String success) {}
    private static final Map<String, Rule> RULES = Map.ofEntries(
        Map.entry("POST /api/v1/auth/register", new Rule(Access.PUBLIC, "201")),
        Map.entry("POST /api/v1/auth/login", new Rule(Access.PUBLIC, "200")),
        Map.entry("GET /api/v1/users/me", new Rule(Access.USER, "200")),
        Map.entry("PUT /api/v1/users/me", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/users", new Rule(Access.ADMIN, "200")),
        Map.entry("PATCH /api/v1/users/{id}/role", new Rule(Access.ADMIN, "200")),
        Map.entry("GET /api/v1/facilities", new Rule(Access.USER, "200")),
        Map.entry("POST /api/v1/facilities", new Rule(Access.ADMIN, "201")),
        Map.entry("GET /api/v1/facilities/{id}", new Rule(Access.USER, "200")),
        Map.entry("PUT /api/v1/facilities/{id}", new Rule(Access.ADMIN, "200")),
        Map.entry("DELETE /api/v1/facilities/{id}", new Rule(Access.ADMIN, "204")),
        Map.entry("GET /api/v1/devices", new Rule(Access.ADMIN, "200")),
        Map.entry("POST /api/v1/devices", new Rule(Access.ADMIN, "201")),
        Map.entry("GET /api/v1/devices/{id}", new Rule(Access.ADMIN, "200")),
        Map.entry("PUT /api/v1/devices/{id}", new Rule(Access.ADMIN, "200")),
        Map.entry("DELETE /api/v1/devices/{id}", new Rule(Access.ADMIN, "204")),
        Map.entry("POST /api/v1/devices/{id}/heartbeat", new Rule(Access.DEVICE, "204")),
        Map.entry("POST /api/v1/occupancy/events", new Rule(Access.DEVICE, "201")),
        Map.entry("GET /api/v1/facilities/{id}/occupancy", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/facilities/{id}/history", new Rule(Access.USER, "200")),
        Map.entry("POST /api/v1/devices/{id}/commands", new Rule(Access.ADMIN, "201")),
        Map.entry("GET /api/v1/devices/{id}/commands", new Rule(Access.ADMIN, "200")),
        Map.entry("GET /api/v1/devices/{id}/commands/{commandId}", new Rule(Access.ADMIN, "200")),
        Map.entry("GET /api/v1/devices/{id}/commands/pending", new Rule(Access.DEVICE, "200")),
        Map.entry("PATCH /api/v1/devices/{id}/commands/{commandId}", new Rule(Access.DEVICE, "200")),
        Map.entry("POST /api/v1/devices/{id}/measurements", new Rule(Access.DEVICE, "201")),
        Map.entry("GET /api/v1/facilities/{id}/measurements", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/facilities/{id}/opening-hours", new Rule(Access.USER, "200")),
        Map.entry("PUT /api/v1/facilities/{id}/opening-hours", new Rule(Access.ADMIN, "200")),
        Map.entry("GET /api/v1/favorites", new Rule(Access.USER, "200")),
        Map.entry("PUT /api/v1/favorites/{facilityId}", new Rule(Access.USER, "200")),
        Map.entry("DELETE /api/v1/favorites/{facilityId}", new Rule(Access.USER, "204")),
        Map.entry("GET /api/v1/facilities/{id}/statistics", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/facilities/{id}/predictions", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/notifications", new Rule(Access.USER, "200")),
        Map.entry("PATCH /api/v1/notifications/{id}/read", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/users/me/notification-preferences", new Rule(Access.USER, "200")),
        Map.entry("PUT /api/v1/users/me/notification-preferences", new Rule(Access.USER, "200"))
    );
    @Bean
    OpenAPI campusflowOpenAPI() {
        return new OpenAPI()
                .info(new Info().title("CampusFlow API").version("1.0")
                        .description("Campus occupancy, facility discovery and embedded device management. See docs/ for integration contracts."))
                .servers(List.of(new Server().url("/").description("Current backend")))
                .components(new Components()
                        .addSecuritySchemes("bearerAuth", new SecurityScheme().type(SecurityScheme.Type.HTTP)
                                .scheme("bearer").bearerFormat("JWT").description("Access token from POST /api/v1/auth/login"))
                        .addSecuritySchemes("deviceApiKey", new SecurityScheme().type(SecurityScheme.Type.APIKEY)
                                .in(SecurityScheme.In.HEADER).name("X-API-Key").description("Gateway key returned once during device registration")));
    }
    @Bean
    OpenApiCustomizer campusflowOperationSecurity() {
        return api -> {
            if (api.getPaths() == null) return;
            api.getPaths().forEach((path,item) -> item.readOperationsMap().forEach((method,op) -> {
                String key=method.name()+" "+path;
                Rule rule=RULES.get(key);
                if (rule==null) throw new IllegalStateException("Undocumented CampusFlow access rule: "+key);
                customize(key,op,rule);
            }));
        };
    }
    private static void customize(String key, Operation op, Rule rule) {
        String accessDescription = switch (rule.access()) {
            case PUBLIC -> "Public endpoint; no credential required.";
            case USER -> "Requires a STUDENT or ADMIN JWT.";
            case ADMIN -> "Requires an ADMIN JWT.";
            case DEVICE -> "Requires the API key of the associated device; do not send a user JWT.";
        };
        op.setDescription((op.getDescription()==null?"":op.getDescription()+"\n\n")+accessDescription);
        op.setSecurity(switch(rule.access()) {
            case PUBLIC -> List.of();
            case DEVICE -> List.of(new SecurityRequirement().addList("deviceApiKey"));
            case USER,ADMIN -> List.of(new SecurityRequirement().addList("bearerAuth"));
        });
        // Swagger's Authorize dialog supplies the header; do not display a duplicate input.
        if (op.getParameters()!=null) op.setParameters(op.getParameters().stream()
                .filter(p -> !("header".equalsIgnoreCase(p.getIn()) && "X-API-Key".equalsIgnoreCase(p.getName())))
                .toList());
        ApiResponses responses=op.getResponses();
        if(responses==null) {responses=new ApiResponses(); op.setResponses(responses);}
        String success=rule.success();
        boolean duplicate=key.equals("POST /api/v1/occupancy/events");
        if(!success.equals("200")) {
            ApiResponse original=responses.get("200");
            if(!responses.containsKey(success)) responses.addApiResponse(success,original==null?new ApiResponse():original);
            if(!duplicate) responses.remove("200");
            if(duplicate && original!=null && original==responses.get(success)) {
                responses.addApiResponse("200",new ApiResponse().description("Duplicate event accepted without changing occupancy").content(original.getContent()));
            }
        }
        ApiResponse primary=responses.get(success);
        if(primary==null) {primary=new ApiResponse();responses.addApiResponse(success,primary);}
        primary.setDescription(switch(success){case "201" -> "Created";case "204" -> "No Content";default -> "OK";});
        if(success.equals("204")) primary.setContent(null);
        if(duplicate && !responses.containsKey("200")) responses.addApiResponse("200",new ApiResponse().description("Duplicate event accepted").content(primary.getContent()));
        if(rule.access()!=Access.PUBLIC) responses.putIfAbsent("401",new ApiResponse().description("Missing or invalid credentials"));
        if(rule.access()==Access.ADMIN || rule.access()==Access.DEVICE) responses.putIfAbsent("403",new ApiResponse().description("Insufficient permissions"));
    }
}
