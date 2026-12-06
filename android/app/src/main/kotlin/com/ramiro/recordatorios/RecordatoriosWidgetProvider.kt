package com.ramiro.recordatorios

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

// Widget de pantalla de inicio.
// La app (o el servicio de 2 minutos) guarda en "json" los recordatorios
// activos; aqui se calcula cuales siguen vigentes, se dibujan los 6
// proximos y se programa un refresco para la hora del siguiente.
class RecordatoriosWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val ahora = System.currentTimeMillis()
        val proximos = calcularProximos(widgetData.getString("json", null), ahora)
        val formato = SimpleDateFormat("EEE d MMM, HH:mm", Locale("es", "MX"))

        val texto = if (proximos.isEmpty()) {
            "Sin recordatorios pendientes"
        } else {
            proximos.take(6).joinToString("\n") { (cuando, titulo) ->
                "• ${formato.format(cuando)}   $titulo"
            }
        }

        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.widget_recordatorios).apply {
                setTextViewText(R.id.widget_lista, texto)
                setTextViewText(R.id.widget_actualizado, widgetData.getString("actualizado", null) ?: "")
                // Al tocar el widget se abre la app
                val abrir = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_raiz, abrir)
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }

        // Refrescar justo despues del siguiente recordatorio para quitarlo
        proximos.firstOrNull()?.let { programarRefresco(context, it.first + 60_000) }
    }

    // Devuelve (fecha en milisegundos, titulo) ordenado por fecha.
    private fun calcularProximos(json: String?, ahora: Long): List<Pair<Long, String>> {
        if (json.isNullOrEmpty()) return emptyList()
        val lista = mutableListOf<Pair<Long, String>>()
        try {
            val arreglo = JSONArray(json)
            for (i in 0 until arreglo.length()) {
                val o = arreglo.getJSONObject(i)
                val proxima = proximaFecha(o.getLong("f"), o.optString("r", "ninguna"), ahora)
                if (proxima != null) lista.add(Pair(proxima, o.optString("t", "")))
            }
        } catch (e: Exception) {
            return emptyList()
        }
        return lista.sortedBy { it.first }
    }

    // Misma regla que en la app: una vez, cada dia o cada semana.
    private fun proximaFecha(fecha: Long, repeticion: String, ahora: Long): Long? {
        if (fecha >= ahora) return fecha
        if (repeticion == "ninguna") return null
        val paso = if (repeticion == "diaria") 1 else 7
        val cal = Calendar.getInstance().apply { timeInMillis = fecha }
        while (cal.timeInMillis < ahora) cal.add(Calendar.DAY_OF_YEAR, paso)
        return cal.timeInMillis
    }

    private fun programarRefresco(context: Context, cuando: Long) {
        val ids = AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, RecordatoriosWidgetProvider::class.java))
        if (ids.isEmpty()) return
        val intent = Intent(context, RecordatoriosWidgetProvider::class.java).apply {
            action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        }
        val pendiente = PendingIntent.getBroadcast(
            context, 4410, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val alarmas = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        alarmas.setAndAllowWhileIdle(AlarmManager.RTC, cuando, pendiente)
    }
}
