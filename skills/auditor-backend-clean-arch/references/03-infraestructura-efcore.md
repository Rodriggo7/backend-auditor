# Referencia 03: Capa de Infraestructura, Entity Framework Core y DI

Esta referencia cubre la Unidad 4 (Infrastructure, Base de Datos y Migraciones) y reglas de DI de la Unidad 2.

---

## 1. Paquetes de Entity Framework Core y Versiones

### Qué inspeccionar en todos los `.csproj` de la solución

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Consistencia exacta de versiones EF Core** | Todos los paquetes `Microsoft.EntityFrameworkCore.*` (`Core`, `Sqlite`/`SqlServer`/`InMemory`, `Tools`, `Design`) en TODOS los proyectos deben compartir exactamente la misma versión (ej. todos `8.0.11` en .NET 8, o todos `10.0.x` si el proyecto usa .NET 10). | `BLOQUEANTE` |
| **Compatibilidad con `TargetFramework`** | La versión mayor de EF Core debe coincidir con el `<TargetFramework>` (EF Core `8.x` para `net8.0`, EF Core `10.x` para `net10.0`). | `BLOQUEANTE` |
| **Paquetes de migraciones presentes** | Si el servicio persiste en BD relacional (SQLite / SQL Server), deben estar instalados `Microsoft.EntityFrameworkCore.Tools` y `Microsoft.EntityFrameworkCore.Design`. | `BLOQUEANTE` |
| **Alineación con versión base de la cátedra** | Si el proyecto usa `.NET 10` (u otra versión distinta a `net8.0` / `8.0.11`), verificar consistencia interna y emitir solo una `NOTA` recordando confirmar si la cátedra permite esa versión. | `NOTA` |
| **Persistencia del segundo servicio** | Si el segundo servicio persiste datos, debe usar EF Core (misma versión). Si es simple y usa EF Core `InMemory` o almacenamiento en memoria, es válido **siempre que esté aclarado en el README**. | `MEJORABLE` |

---

## 2. `DbContext` y Configuraciones Fluent API

### Qué inspeccionar en `*.Infrastructure/Persistence/`

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **`ApplyConfigurationsFromAssembly`** | En `OnModelCreating`, usar `modelBuilder.ApplyConfigurationsFromAssembly(typeof(ApplicationDbContext).Assembly);` con clases separadas `IEntityTypeConfiguration<T>`. | `MEJORABLE` |
| **GUIDs generados en Dominio** | Configurar `builder.Property(x => x.Id).ValueGeneratedNever();` para que EF Core no intente autogenerar claves que ya nacen en el Dominio. | `MEJORABLE` |
| **Precisión monetaria** | Propiedades `decimal` de dinero (`Price`, `UnitPrice`, `Total`, `Amount`) deben configurar `HasColumnType("decimal(18,2)")` o `HasPrecision(18, 2)`. | `MEJORABLE` |
| **Propiedades calculadas ignoradas** | Propiedades calculadas en C# (ej. `Subtotal => UnitPrice * Quantity`) deben configurarse con `builder.Ignore(x => x.Subtotal);`. | `MEJORABLE` |
| **Backing fields en colecciones privadas** | Si una entidad encapsula `private readonly List<T> _items` con `IReadOnlyCollection<T> Items`, verificar que EF Core pueda hidratarla correctamente (ej. `builder.Metadata.FindNavigation(nameof(Order.Items))?.SetPropertyAccessMode(PropertyAccessMode.Field);` o `builder.Navigation(x => x.Items).UsePropertyAccessMode(PropertyAccessMode.Field);`). | `MEJORABLE` |
| **Enums legibles** | Configurar `HasConversion<string>()` en enums persistidos (ej. `OrderStatus`) o verificar que el manejo de conversión sea consistente en consultas y migraciones. | `NOTA` |

### Ejemplo genérico de referencia (Fluent API)
```csharp
public class InvoiceConfiguration : IEntityTypeConfiguration<Invoice>
{
    public void Configure(EntityTypeBuilder<Invoice> builder)
    {
        builder.ToTable("Invoices");
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).ValueGeneratedNever();
        builder.Property(i => i.Total).HasColumnType("decimal(18,2)").IsRequired();
        builder.Property(i => i.Status).HasConversion<string>().HasMaxLength(30);

        builder.HasMany(i => i.Lines)
            .WithOne()
            .HasForeignKey(l => l.InvoiceId)
            .OnDelete(DeleteBehavior.Cascade);

        builder.Navigation(i => i.Lines)
            .UsePropertyAccessMode(PropertyAccessMode.Field);
    }
}
```

---

## 3. Repositorios

### Qué inspeccionar en `*.Infrastructure/Persistence/Repositories/` (o `Repositories/`)

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **Nunca exponer `IQueryable<T>`** | Ningún método de repositorio debe retornar `IQueryable<T>` hacia `Application` o `Api`. Siempre materializar (`ToListAsync`, `FirstOrDefaultAsync`, etc.). | `BLOQUEANTE` |
| **`AsNoTracking()` en lecturas** | Las consultas de solo lectura (`GetAllAsync`, búsquedas, filtros) deben usar `.AsNoTracking()` para evitar overhead innecesario del Change Tracker. | `MEJORABLE` |
| **Eager Loading (`.Include`)** | Al traer agregados con hijos (ej. una Orden con sus `OrderItems`), usar `.Include(x => x.Items)` para evitar datos vacíos o problema N+1. | `BLOQUEANTE` |
| **Sin lógica de negocio en repositorios** | Los repositorios solo acceden a datos. Validaciones de stock, cálculos de totales o cambios de estado de negocio no deben vivir en el repositorio. | `BLOQUEANTE` |

---

## 4. Inyección de Dependencias (DI) y Ciclos de Vida

### Qué inspeccionar en `DependencyInjection.cs` / `InfrastructureServiceExtensions.cs` y `Program.cs`

| Regla | Qué verificar | Severidad si falla |
|-------|---------------|--------------------|
| **DbContext y Repositorios SIEMPRE Scoped** | `AddDbContext<...>()` (Scoped por defecto) y repositorios registrados con `AddScoped<...>`. Registrar `DbContext` o un repositorio como `Singleton` es un error crítico de concurrencia (EF Core no es thread-safe). | `BLOQUEANTE` |
| **Extension Method en Infrastructure** | Centralizar el registro de servicios de infraestructura en un método de extensión (`AddInfrastructure` / `AddInfrastructureServices`) llamado desde `Program.cs` para no acoplar la capa API a las implementaciones concretas. | `MEJORABLE` |
| **Connection String en configuración** | La cadena de conexión debe leerse desde `configuration.GetConnectionString(...)` (`appsettings.json`), nunca hardcodeada en el código C#. | `BLOQUEANTE` |

### Ejemplo genérico de referencia (DI limpio)
```csharp
public static class InfrastructureServiceExtensions
{
    public static IServiceCollection AddInfrastructure(
        this IServiceCollection services,
        IConfiguration configuration)
    {
        services.AddDbContext<LibraryDbContext>(options =>
            options.UseSqlite(configuration.GetConnectionString("DefaultConnection")));

        // SIEMPRE Scoped: una instancia por request HTTP
        services.AddScoped<IBookRepository, BookRepository>();
        services.AddScoped<ILoanRepository, LoanRepository>();

        return services;
    }
}
```

---

## 5. Migraciones

- Verificar que exista la carpeta `Migrations/` en `Infrastructure` (cuando usa BD relacional como SQLite o SQL Server) con migraciones generadas y un `*ModelSnapshot.cs`.
- Verificar que las configuraciones recientes (nuevos estados, propiedades o tablas) parezcan reflejadas en el snapshot de migraciones; si se ven propiedades nuevas en entidades que no figuran en el snapshot, marcarlo como `BLOQUEANTE` (migración pendiente).
