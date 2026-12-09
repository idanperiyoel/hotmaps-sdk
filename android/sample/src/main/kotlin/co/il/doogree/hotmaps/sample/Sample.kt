package co.il.doogree.hotmaps.sample

import android.app.Activity
import android.app.Application
import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import co.il.doogree.hotmaps.HotMaps

class SampleApp : Application() {
    override fun onCreate() {
        super.onCreate()
        HotMaps.start(this, "YOUR_SITE_ID")
    }
}

private fun Activity.column(): LinearLayout = LinearLayout(this).apply {
    orientation = LinearLayout.VERTICAL
    gravity = Gravity.CENTER_HORIZONTAL
    setPadding(48, 160, 48, 48)
}

class MainActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val root = column()
        root.addView(TextView(this).apply { text = "HotMaps Sample — Home"; textSize = 24f })
        root.addView(EditText(this).apply { hint = "Search products" })
        root.addView(EditText(this).apply {
            hint = "Password (must be masked in the recording)"
            inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD
        })
        root.addView(Button(this).apply {
            text = "Add to cart"
            setOnClickListener { HotMaps.track("add_to_cart", mapOf("sku" to "demo-1", "value" to 49.9)) }
        })
        root.addView(Button(this).apply {
            text = "Open cart"
            setOnClickListener { startActivity(Intent(this@MainActivity, CartActivity::class.java)) }
        })
        root.addView(Button(this).apply {
            text = "Login as demo user"
            setOnClickListener { HotMaps.identify("demo-user-1", mapOf("plan" to "qa")) }
        })
        setContentView(root)
    }
}

class CartActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val root = column()
        root.addView(TextView(this).apply { text = "Cart"; textSize = 24f })
        root.addView(Button(this).apply {
            text = "Pay"
            setOnClickListener { HotMaps.stage("checkout"); HotMaps.track("purchase", mapOf("value" to 49.9)) }
        })
        root.addView(TextView(this).apply { text = "This label looks tappable but does nothing"; textSize = 18f; setPadding(0, 40, 0, 40) })
        root.addView(Button(this).apply {
            text = "Freeze 7s (ANR test)"
            setOnClickListener { Thread.sleep(7000) }
        })
        root.addView(Button(this).apply {
            text = "Crash (crash test)"
            setOnClickListener { throw IllegalStateException("Demo crash from the cart screen") }
        })
        setContentView(root)
    }
}
