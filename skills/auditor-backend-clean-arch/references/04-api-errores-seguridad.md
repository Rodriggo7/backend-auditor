# Referencia 04: Capa de Presentación (API), Manejo de Errores y Seguridad

Esta referencia cubre la Unidad 2 (Web API), Unidad 5 (Manejo de Errores RFC 7807) y Seguridad (JWT, BCrypt, RBAC).

---

## 1. Controllers Limpios (Thin Controllers)

### Qué inspeccionar en `*.Api/Controllers/`

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Delegación total a MediatR** | Los controllers solo inyectan `ISender` / `IMediator` (y servicios auxiliares de presentación si corresponde), envían Commands/Queries y devuelven códigos HTTP adecuados (`Ok`, `CreatedAtAction`, `NoContent`). | `BLOQUEANTE` |
| **Sin `try/catch` en controllers** | Ningún endpoint debe envolver la ejecución en bloques `try/catch` para traducir excepciones a HTTP; esa responsabilidad es exclusiva del `GlobalExceptionHandler`. | `BLOQUEANTE` |
| **Sin acceso directo a BD o repositorios** | Un controller nunca debe inyectar `DbContext` ni repositorios concretos saltándose la capa `Application`. | `BLOQUEANTE` |
| **Sin entidades de dominio en respuestas/parámetros** | Ningún action method recibe ni retorna entidades de `*.Domain.Entities`. Solo DTOs o Commands/Queries. | `BLOQUEANTE` |
| **Lectura repetida de Claims** | Si varios métodos repiten manualmente `User.FindFirst(ClaimTypes.NameIdentifier)?.Value` y `User.FindFirst(ClaimTypes.Role)?.Value`, sugerir extraerlo a una abstracción `ICurrentUserService` (Principio SRP). | `MEJORABLE` |

---

## 2. Manejo Centralizado de Errores (`GlobalExceptionHandler` + RFC 7807)

### Qué inspeccionar en `*.Api/Middleware/` (o carpeta de errores) y `Program.cs`

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Implementación de `IExceptionHandler`** | Existe una clase `GlobalExceptionHandler : IExceptionHandler` que construye y responde en formato `ProblemDetails` (estándar RFC 7807). | `BLOQUEANTE` |
| **Registro en DI** | `builder.Services.AddExceptionHandler<GlobalExceptionHandler>();` y `builder.Services.AddProblemDetails();` presentes en `Program.cs`. | `BLOQUEANTE` |
| **Orden del middleware** | `app.UseExceptionHandler();` debe estar al **principio** del pipeline de middlewares para capturar cualquier excepción que burbujee desde capas internas. | `BLOQUEANTE` |
| **Orden correcto en el `switch` de excepciones** | Las excepciones derivadas más específicas (`NotFoundException` -> 404, `ValidationException` -> 400, `UnauthorizedAccessException` -> 401) deben evaluarse **ANTES** que la clase base `DomainException` (-> 422 o 400). De lo contrario, un 404 termina respondiendo 422. | `BLOQUEANTE` |
| **No filtrar stack traces en producción** | Para excepciones genéricas (`500 Internal Server Error`), no exponer detalles internos sensibles o stack traces crudos en producción. | `MEJORABLE` |

### Ejemplo genérico de referencia (Orden en `GlobalExceptionHandler`)
```csharp
var (statusCode, title) = exception switch
{
    ValidationException       => (StatusCodes.Status400BadRequest, "Error de validación"),
    ResourceNotFoundException => (StatusCodes.Status404NotFound, "Recurso no encontrado"),
    DomainException           => (StatusCodes.Status422UnprocessableEntity, "Regla de negocio violada"),
    UnauthorizedAccessException => (StatusCodes.Status401Unauthorized, "No autorizado"),
    _                         => (StatusCodes.Status500InternalServerError, "Error interno del servidor")
};
```

---

## 3. Seguridad: JWT, BCrypt y Autorización por Roles (RBAC)

### Qué inspeccionar en E-Commerce (`Domain`, `Application`, `Infrastructure`, `Api`)

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Hashing seguro de contraseñas** | Contraseñas hasheadas con `BCrypt.Net-Next` detrás de una interfaz `IPasswordHasher` en `Application`, implementada en `Infrastructure`. Nunca guardar contraseñas en texto plano. | `BLOQUEANTE` |
| **Generación de JWT desacoplada** | Interfaz `IJwtProvider` / `ITokenService` en `Application`, implementación concreta en `Infrastructure`. El token incluye claims estándar (`Sub`/`NameIdentifier`, `Email`, `Role`). | `BLOQUEANTE` |
| **Validación JWT en `Program.cs`** | `AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(...)` validando Issuer, Audience, Lifetime e IssuerSigningKey leídos desde configuración (`appsettings` / user-secrets). | `BLOQUEANTE` |
| **Orden de middlewares de seguridad** | `app.UseAuthentication();` debe aparecer estrictamente **ANTES** de `app.UseAuthorization();`. | `BLOQUEANTE` |
| **Endpoints protegidos con Roles** | Existen endpoints administrativos efectivamente decorados con `[Authorize(Roles = "Admin")]` (ej. gestión de productos o consulta general de órdenes), y endpoints de usuario con `[Authorize]`. | `BLOQUEANTE` |
| **Usuario Admin creable en runtime** | **REQUISITO CRÍTICO:** Debe existir una forma real de tener un usuario `Admin` en runtime (un **Seeder** al arrancar la app o un endpoint/mecanismo dedicado). Si el `Register` siempre asigna `"User"` y no hay seeder ni forma de crear un Admin, los endpoints `[Authorize(Roles = "Admin")]` quedan inalcanzables. | `BLOQUEANTE` |
| **Aislamiento de recursos por usuario** | En endpoints como `GET /api/orders/{id}`, verificar que un usuario común no pueda consultar órdenes de otro usuario (solo las propias o si tiene rol `Admin`). | `MEJORABLE` |
| **Documentación OpenAPI con soporte Bearer** | Debe haber una forma de probar los endpoints protegidos desde la documentación interactiva. Valen **cualquiera** de estos enfoques:<br>• **Swashbuckle** (lo típico en .NET 8): `AddSwaggerGen` con `AddSecurityDefinition("Bearer", ...)` y `AddSecurityRequirement(...)`.<br>• **`Microsoft.AspNetCore.OpenApi`** (el de las plantillas de .NET 9/10): `builder.Services.AddOpenApi(...)` + `app.MapOpenApi()`, con el esquema Bearer declarado (ej. con un document transformer) y una UI como **Scalar** (`app.MapScalarApiReference()`) o Swagger UI apuntando a `/openapi/v1.json`.<br>**No exijas Swashbuckle** en proyectos .NET 9/10: lo que se evalúa es poder autenticarse con Bearer desde la UI, no la librería usada. | `MEJORABLE` |
| **Secretos no hardcodeados en C#** | Ni la clave JWT (`Secret`/`Key`) ni las credenciales del Admin sembrado pueden estar escritas dentro de clases `.cs`: tienen que venir de `IConfiguration` (`appsettings` / user-secrets / variables de entorno). Si en `appsettings.json` la clave JWT tiene menos de 32 caracteres (256 bits para HMAC-SHA256), avisá, porque falla en runtime. | `BLOQUEANTE` |

### Ejemplo genérico de referencia (Seeder de Admin al inicio)
```csharp
// En Infrastructure/Persistence/DataSeeder.cs
public static async Task SeedAdminAsync(
    LibraryDbContext context,
    IPasswordHasher hasher,
    IConfiguration configuration,
    CancellationToken ct = default)
{
    // Las credenciales salen de configuración, NUNCA quedan escritas en el .cs
    var adminEmail = configuration["SeedAdmin:Email"]
        ?? throw new InvalidOperationException("Falta configurar SeedAdmin:Email.");
    var adminPassword = configuration["SeedAdmin:Password"]
        ?? throw new InvalidOperationException("Falta configurar SeedAdmin:Password.");

    if (await context.Members.AnyAsync(m => m.Email == adminEmail, ct))
        return;

    var admin = Member.CreateAdmin(adminEmail, "Administrador", hasher.Hash(adminPassword));
    context.Members.Add(admin);
    await context.SaveChangesAsync(ct);
}
```

Dónde poner esos valores:
```bash
# Opción recomendada en desarrollo: user-secrets (no se versiona)
dotnet user-secrets set "SeedAdmin:Email" "admin@library.local"
dotnet user-secrets set "SeedAdmin:Password" "<contraseña-de-prueba>"
```
- En un trabajo práctico también se acepta ponerlas en `appsettings.Development.json`, siempre que el README documente las credenciales de prueba (ver Referencia 05). Lo que **no** se acepta es dejar la contraseña escrita en una clase `.cs`.
