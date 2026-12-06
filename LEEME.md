# AltCraftCenter 0.4.2 (WoW Forever, Interface 16001)

Todas las profesiones y recetas de tus personajes del reino en una ventana.

**Idioma:** sigue el del juego. Español en clientes esES/esMX; inglés en el resto. Si cambias el idioma del juego,
vuelve a abrir cada profesión para actualizar los nombres de las secciones.

## Uso
- `/acc` (o `/altcraftcenter`, o el menú de addons del minimapa): abre/cierra la ventana.
- Botón pequeño con el yunque arriba a la derecha de la ventana de profesiones: abre AltCraftCenter en esa receta.
- Clic izquierdo en una profesión: ver sus recetas. Clic derecho: abrir la ventana estándar de esa profesión.
- Pasa el ratón por una profesión para ver el nivel de cada personaje.
- `/acc lista` personajes guardados · `/acc borrar Nombre` olvida un personaje de este reino.

**Importante:** cada personaje tiene que abrir una vez la ventana de cada profesión para que AltCraftCenter registre sus recetas
(el juego solo da la lista de recetas con la profesión abierta). Los niveles se leen solos al entrar.

## Qué hace
- Columna izquierda compacta con cada profesión, el nivel más alto y quién lo tiene (+N otros).
- Recetas de toda la cuenta; las que no conoce el personaje actual salen en gris con el nombre de quien la conoce.
  El botón de filtro alterna: todas las de la cuenta / solo este personaje / incluir no aprendidas.
- Detalle: componentes (tienes/necesitas), Fabricar, Ganancia (subasta o vendedor, lo que pague más), Ganancia desencantado.
- Crear / Crear todo: solo si el personaje tiene la profesión, la receta y los materiales. Si la profesión no está abierta,
  abre la ventana estándar en esa receta para crear ahí, exactamente como siempre.
- En la ventana estándar añade "Ganancia desencantado" y "También la conocen" bajo las líneas de Auctionator.
- Al pasar el ratón por un objeto receta (patrón, esquema, fórmula...) indica "Ya la conoce:" con los otros
  personajes del reino que ya la saben. El actual no se repite: eso ya lo marca el juego.
- Shift + clic en el objeto o en un componente: lo enlaza en el chat; con la subasta abierta (y sin estar escribiendo), lo busca.
- Shift + clic en una receta de la columna central: en la subasta busca el objeto y todos sus componentes.
- La ventana se redimensiona con el tirador de la esquina inferior derecha.
- "Orden" (arriba a la derecha): original, beneficio o nivel de crafteo, dentro de cada sección.
- Pestaña "Rentabilidad": todas las recetas en una lista ordenada por beneficio de venta o de desencantado (solo las que tienen cifra en el modo elegido).
- Botón "?" abajo a la derecha: abre la pestaña de What's Training?.

## Precios
Solo Auctionator: subasta = último precio escaneado; venta neta = precio x 0,95 (comisión que usa Auctionator).
Coste de componentes = lo más barato entre vendedor (si Auctionator lo vio en un mercader) y subasta.
Valor de desencantamiento: mismo cálculo que Disenchantry 1.3.4 (MIT, x_Raven_x y Rakuga), con precios de Auctionator.
Se refresca cuando Auctionator actualiza su base de datos.
