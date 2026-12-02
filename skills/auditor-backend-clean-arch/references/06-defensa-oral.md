# Referencia 06: Simulacro Interactivo de Defensa Oral

Usá esta referencia exclusivamente en el **Modo 3 (Simulacro de Defensa Oral)**.

---

## Protocolo del Simulacro

1. **Inspección previa obligatoria:** Antes de lanzar la primera pregunta, leé el repositorio del estudiante para identificar nombres reales de sus clases, entidades, handlers, repositorios, `Program.cs`, `appsettings.json`, migraciones y el segundo servicio.
2. **Dinámica 1 pregunta por turno:**
   - Hacé **UNA sola pregunta a la vez**, señalando el archivo o clase real del proyecto del estudiante (ej. *"Abrí tu `CreateOrderHandler.cs` y tu `Order.cs`..."*).
   - Esperá la respuesta del estudiante.
   - Evaluá su respuesta con este formato conciso:
     - **Veredicto:** `SÓLIDA` | `INCOMPLETA` | `A REFORZAR`
     - **Qué estuvo bien:** Qué conceptos explicó con claridad.
     - **Qué sumar para el 10:** Palabras clave técnicas, detalles de su propio código o matices que conviene agregar.
     - **Respuesta modelo breve (2-4 líneas):** Cómo sonaría una respuesta redonda frente al tribunal.
   - Pasá a la siguiente pregunta.
3. **Adaptación de extensión:** Preguntale al inicio si prefiere un **Simulacro Express (5 preguntas clave)** o un **Simulacro Completo (12 a 16 preguntas)**, o si quiere enfocarse en un bloque puntual (Dominio, CQRS, EF Core, Seguridad, Distribuido).
4. **Cierre del simulacro:** Al terminar, entregá un resumen con:
   - Puntaje orientativo por bloque temático.
   - Top 3 temas que domina bien.
   - Top 3 temas para repasar antes de rendir (con el archivo exacto de su proyecto que debería tener abierto).

---

## Banco de Preguntas de la Cátedra (Anclar siempre al código real)

### Bloque A — Arquitectura, Regla de Dependencia y `Program.cs`
1. **Capas y Dependency Rule:** *"Señalá las 4 capas de tu solución y justificá la Regla de Dependencia: ¿por qué `Application` no referencia a `Infrastructure` y qué ganarías si mañana cambiamos SQLite por PostgreSQL?"*
   - *Claves esperadas:* Dependencias apuntan hacia adentro, DIP (SOLID), independencia de framework/BD, testabilidad sin BD real.
2. **Paridad del segundo servicio:** *"Mostrá la estructura de tu segundo servicio y explicá cómo mantiene la misma Clean Architecture que el e-commerce."*
   - *Claves esperadas:* Mismas 4 capas, dominio independiente, CQRS/MediatR, puerto y solución propios.
3. **Composition Root (`Program.cs`) y Extension Methods:** *"En tu `Program.cs` llamás a un método de extensión para registrar Infraestructura en vez de poner `AddDbContext` y `AddScoped` directo ahí. ¿Por qué conviene hacerlo así y por qué `DbContext` y los repositorios van como `Scoped` y nunca `Singleton`?"*
   - *Claves esperadas:* Separación de responsabilidades, no acoplar API a detalles de Infraestructura, EF Core `DbContext` no es thread-safe (concurrencia entre requests HTTP).

### Bloque B — Dominio Rico (DDD) y Persistencia (EF Core)
4. **Regla de negocio en el Dominio:** *"Señalá en tu código dónde vive una regla de negocio concreta (por ejemplo, descuento de stock o cálculo del total) y explicá por qué vive en la entidad y no en el Handler."*
   - *Claves esperadas:* Dominio rico vs anémico, encapsulamiento (`private set`, `IReadOnlyCollection`), imposibilidad de dejar el agregado en estado inconsistente.
5. **Hidratación de colecciones privadas / Fluent API:** *"Si tu lista de ítems (`_items`) es privada y tu constructor vacío es `private`, ¿cómo logra EF Core reconstruir la entidad desde la base de datos? ¿Y por qué configuraste `ValueGeneratedNever()` y `decimal(18,2)`?"*
   - *Claves esperadas:* Reflection + Fluent API (`UsePropertyAccessMode(PropertyAccessMode.Field)`), el `Guid` nace en el Dominio (no autoincremental de BD), precisión monetaria para evitar redondeos.
6. **Interfaces de repositorio y Migraciones:** *"Mostrá dónde definiste la interfaz del repositorio y dónde la implementaste. Después abrí una migración y explicá qué generó en la base de datos."*
   - *Claves esperadas:* DIP (interfaz en Domain/Application, implementación EF Core en Infrastructure), `Up()`/`Down()`, versionado del esquema, `AsNoTracking()` en lecturas / `.Include()` en eager loading.

### Bloque C — CQRS, MediatR, Validaciones y Errores
7. **Command vs Query:** *"Mostrá un Command y una Query concretos de tu proyecto con sus Handlers, y explicá la diferencia conceptual y práctica entre ambos."*
   - *Claves esperadas:* CQRS (escritura muta estado usando entidades y reglas; lectura consulta datos y retorna DTOs, idealmente con `AsNoTracking`).
8. **¿Por qué MediatR y no lógica en el Controller?:** *"¿Por qué usaste MediatR en lugar de resolver la lógica directamente en el Controller o inyectar 5 servicios en el constructor del Controller?"*
   - *Claves esperadas:* Patrón Mediator, desacoplamiento, controllers delgados ("carteros"), pipeline transversal (`ValidationBehavior` con FluentValidation antes del Handler).
9. **Manejo centralizado de errores:** *"Veo que tus controllers no tienen `try/catch`. ¿Qué pasa paso a paso si un usuario pide un ID que no existe o manda una cantidad negativa?"*
   - *Claves esperadas:* `ValidationBehavior` lanza `ValidationException` / Handler lanza `NotFoundException` (DomainException) -> burbujea al `GlobalExceptionHandler` (`app.UseExceptionHandler()` primero en el pipeline) -> traduce a HTTP 400/404 en formato `ProblemDetails` (RFC 7807).

### Bloque D — Comunicación Distribuida y Resiliencia
10. **`IHttpClientFactory` vs `new HttpClient()`:** *"Mostrá dónde registrás tu cliente HTTP (`AddHttpClient`) y explicá por qué usás `IHttpClientFactory` en vez de hacer `new HttpClient()` dentro del Handler."*
    - *Claves esperadas:* Manejo del pool de conexiones (`HttpMessageHandler`), evita socket exhaustion y problemas de cambios de DNS, permite inyectar configuración y políticas de resiliencia.
11. **DTOs de contrato entre servicios:** *"Señalá los DTOs de request y response que viajan entre el E-Commerce y tu segundo servicio. ¿Por qué no enviás o devolvés directamente la entidad de Dominio por HTTP?"*
    - *Claves esperadas:* Desacoplamiento de contratos externos vs modelo interno, seguridad (no filtrar campos internos), evitar referencias circulares y ruptura de clientes ante cambios de dominio.
12. **Trazado end-to-end en voz alta:** *"Recorré una request completa en voz alta: desde que llega al endpoint del E-Commerce, pasa por MediatR, llama al segundo servicio, procesa la respuesta y actualiza el estado de la orden en la BD."*
    - *Claves esperadas:* Secuencia exacta de capas afuera->adentro->infraestructura HTTP->segundo servicio->dominio->persistencia->respuesta HTTP.
13. **Configuración de URL y manejo de caídas:** *"¿De dónde sale la URL del segundo servicio y qué tenés que tocar si cambia el puerto? Además, ¿qué pasa exactamente en tu código si el segundo servicio está apagado o tarda demasiado?"*
    - *Claves esperadas:* `appsettings.json` (sin recompilar), timeout (`HttpClient.Timeout` si no hay resiliencia, o `AttemptTimeout`/`TotalRequestTimeout` dentro de `AddStandardResilienceHandler` si la hay, sin que uno anule al otro), captura de excepción HTTP, estado final en el que queda la orden y respuesta clara al cliente.

### Bloque E — Seguridad (JWT, Autenticación y Autorización)
14. **Generación de JWT y Claims:** *"Mostrá dónde se genera el JWT en el login, cómo está desacoplado en Clean Architecture y qué claims lleva adentro el token."*
    - *Claves esperadas:* `IJwtProvider` en Application, implementación en Infrastructure, firma simétrica con clave desde config, claims `Sub`/`NameIdentifier`, `Email`, `Role`, expiración (`exp`).
15. **Autenticación vs Autorización sobre tu código:** *"Explicá, señalando tu propio código, la diferencia entre Autenticación y Autorización, y por qué importa el orden de `UseAuthentication()` y `UseAuthorization()` en `Program.cs`."*
    - *Claves esperadas:* Autenticación = quién sos (validar JWT, 401 si falla); Autorización = qué permisos tenés (`[Authorize(Roles = "Admin")]`, 403 si sos User); primero se identifica al usuario y luego se evalúan sus permisos.
16. **Roles y creación de Admin:** *"Mostrá un endpoint protegido con `[Authorize(Roles = "Admin")]`, explicá cómo demostrás que un usuario común no entra y cómo se crea el usuario Admin en runtime."*
    - *Claves esperadas:* Endpoint concreto, comportamiento 403 Forbidden con token de `User`, explicación del Seeder o endpoint dedicado de creación de Admin.
